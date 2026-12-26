import Foundation
import Observation
import os
import ProductKit
import TrainingKit
import UserNotifications

/// Local reminders: one on each training day at the athlete's time, and one before a free trial
/// becomes a paid plan. Nothing is sent from a server.
@MainActor
@Observable
final class ReminderService {
    enum Permission: Equatable {
        case unknown
        case notAsked
        case allowed
        case denied
    }

    private(set) var permission: Permission = .unknown

    nonisolated private static let sessionPrefix = "session."
    nonisolated private static let trialID = "trial-ending"
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let calendar: Calendar
    /// The newest request wins, so two plan changes in a row never leave a stale reminder.
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    private let logger = Logger(subsystem: "app.kesta", category: "Reminders")

    init(preferences: Preferences, calendar: Calendar = .current) {
        self.preferences = preferences
        self.calendar = calendar
    }

    /// Which reminder a notification is. `nil` for anything Kesta didn't send.
    nonisolated static func kind(ofNotification id: String) -> AnalyticsEvent.Reminder? {
        if id == trialID { return .trialEnding }
        return id.hasPrefix(sessionPrefix) ? .training : nil
    }

    func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permission = switch settings.authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    /// Asks once; iOS only shows its question the first time. Returns whether reminders can show.
    @discardableResult
    func requestPermission() async -> Bool {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.notice("Asking for notifications failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        await refreshPermission()
        return permission == .allowed
    }

    /// Cancels anything waiting that Kesta didn't schedule: an earlier version's reminders stay
    /// with iOS after an update and would still show, about a plan that's gone.
    func removeUnknown() async {
        let center = UNUserNotificationCenter.current()
        let unknown = await center.pendingNotificationRequests().map(\.identifier).filter { !$0.hasPrefix(Self.sessionPrefix) && $0 != Self.trialID }
        guard !unknown.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: unknown)
        logger.notice("Removed \(unknown.count, privacy: .public) reminders from an earlier version")
    }

    // MARK: - Training days

    /// Makes the pending reminders match the plan and the settings.
    func reschedule(for sessions: [PlannedSession]) {
        let earlier = scheduling
        earlier?.cancel()
        scheduling = Task {
            await earlier?.value
            guard !Task.isCancelled else { return }
            await schedule(sessions)
        }
    }

    private func schedule(_ sessions: [PlannedSession]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.sessionPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard preferences.remindsOnTrainingDays, !Task.isCancelled else { return }
        await refreshPermission()
        guard permission == .allowed else { return }

        let ahead = sessions.filter { $0.status == .planned }
        let byID = Dictionary(ahead.map { ($0.id, $0) }) { first, _ in first }
        let reminders = ReminderPlanner.reminders(
            for: ahead.map { RemindableSession(id: $0.id, day: $0.date) },
            hour: preferences.reminderMinutes / 60,
            minute: preferences.reminderMinutes % 60,
            now: .now,
            calendar: calendar
        )
        for reminder in reminders {
            guard !Task.isCancelled, let session = byID[reminder.sessionID] else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: SessionCopy.name(for: session))
            content.body = String(localized: "\(session.displayMinutes) min today, whenever suits you.")
            content.sound = .default
            content.threadIdentifier = "training"
            await add(content, id: Self.sessionPrefix + reminder.sessionID.uuidString, at: reminder.fireDate)
        }
    }

    // MARK: - The trial

    /// Whether a trial's end can be announced in time, so the app never promises one it can't keep.
    func canRemindBeforeTrialEnds(_ expires: Date) -> Bool {
        ReminderPlanner.trialEnding(expires: expires, now: .now, calendar: calendar) != nil
    }

    /// Says a trial is about to turn into a paid plan. Pass `nil` when there's no such trial.
    func remindBeforeTrialEnds(_ expires: Date?) async {
        let center = UNUserNotificationCenter.current()
        guard let expires, let fire = ReminderPlanner.trialEnding(expires: expires, now: .now, calendar: calendar) else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.trialID])
            return
        }
        await refreshPermission()
        guard permission == .allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your free trial ends \(expires.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
        content.body = String(localized: "Kesta Pro starts then. To stop it, cancel at least a day before in your Apple Account.")
        content.sound = .default
        await add(content, id: Self.trialID, at: fire)
    }

    func removeAll() {
        scheduling?.cancel()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func add(_ content: UNMutableNotificationContent, id: String, at date: Date) async {
        let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            logger.error("Couldn't schedule a reminder: \(String(describing: type(of: error)), privacy: .public)")
        }
    }
}

/// Counts reminders that brought someone back. Opening one only opens Kesta, where today's session
/// already is. Not tied to an actor: iOS calls it from wherever it likes.
nonisolated final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    private let analytics: any AnalyticsSink

    init(analytics: any AnalyticsSink) {
        self.analytics = analytics
        super.init()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let reminder = ReminderService.kind(ofNotification: response.notification.request.identifier) {
            analytics.track(.reminderOpened(reminder))
        }
        completionHandler()
    }
}
