import ProductKit
import SwiftUI
import TrainingKit
import UIKit

/// Settings → Reminders: a notification on training days, at a time the athlete picks.
struct ReminderSettingsSection: View {
    let environment: AppEnvironment
    @Environment(\.openURL) private var openURL

    private var preferences: Preferences { environment.preferences }
    private var isBlocked: Bool { preferences.remindsOnTrainingDays && environment.reminders.permission == .denied }

    var body: some View {
        SettingsGroup("reminders", footer: isBlocked ? "Notifications are off for Kesta, so reminders can't show." : "One on each training day. Nothing on rest days.") {
            ToggleRow(title: "Training days", isOn: Binding {
                preferences.remindsOnTrainingDays
            } set: { on in
                Task { await environment.setReminders(on, from: .settings) }
            })
            if preferences.remindsOnTrainingDays {
                Hairline()
                if isBlocked {
                    ActionRow(title: "Turn on notifications") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                } else {
                    ReminderTimeRow(preferences: preferences) { environment.updateReminders() }
                }
            }
        }
        .task { await environment.reminders.refreshPermission() }
    }
}

/// The time of day, on the system's own picker.
private struct ReminderTimeRow: View {
    let preferences: Preferences
    let changed: () -> Void

    var body: some View {
        DatePicker(selection: time, displayedComponents: .hourAndMinute) {
            Text("Time")
                .font(.body)
                .foregroundStyle(KestaColor.ink)
        }
        .frame(minHeight: HitTarget.standard)
        .padding(.vertical, Spacing.xSmall)
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: preferences.reminderMinutes / 60, minute: preferences.reminderMinutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            preferences.reminderMinutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
            changed()
        }
    }
}

/// On Today, with a new plan: the offer to be reminded, answered once.
struct ReminderOfferCard: View {
    let environment: AppEnvironment

    static func isOffered(in environment: AppEnvironment) -> Bool {
        !environment.preferences.answeredReminderOffer && !environment.preferences.remindsOnTrainingDays
    }

    var body: some View {
        OfferCard(title: "A nudge on training days", detail: "One reminder on the days you train, nothing on the others.") {
            VStack(spacing: Spacing.small) {
                ReminderTimeRow(preferences: environment.preferences) {}
                Button("Remind me") {
                    Task { await environment.setReminders(true, from: .today) }
                }
                .buttonStyle(.secondary)
            }
        } onDismiss: {
            environment.preferences.answeredReminderOffer = true
        }
    }
}

extension AppEnvironment {
    /// Turns training-day reminders on or off, asking iOS for permission the first time.
    func setReminders(_ on: Bool, from place: AnalyticsPlace) async {
        preferences.answeredReminderOffer = true
        // Stays on when iOS says no, so Settings can explain it and the way to fix it.
        preferences.remindsOnTrainingDays = on
        if on { await reminders.requestPermission() }
        updateReminders()
        describeContext()
        analytics.track(.remindersChanged(on: on && reminders.permission == .allowed, place: place))
    }

    func updateReminders() {
        guard let snapshot = training.snapshot else { return }
        reminders.reschedule(for: snapshot.block.sessions)
    }
}
