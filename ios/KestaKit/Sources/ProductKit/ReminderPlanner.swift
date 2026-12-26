import Foundation

/// A planned session, as far as reminders care.
public struct RemindableSession: Hashable, Sendable {
    public var id: UUID
    /// The start of the day it's planned for.
    public var day: Date

    public init(id: UUID, day: Date) {
        self.id = id
        self.day = day
    }
}

/// One reminder to schedule.
public struct PlannedReminder: Hashable, Sendable {
    public var sessionID: UUID
    public var fireDate: Date

    public init(sessionID: UUID, fireDate: Date) {
        self.sessionID = sessionID
        self.fireDate = fireDate
    }
}

/// Works out which reminders to schedule. iOS keeps at most 64 pending notifications per app, so
/// this looks two weeks ahead and is run again whenever the plan changes or Kesta opens.
public enum ReminderPlanner {
    public static let horizonDays = 14

    /// One reminder per day with a session still to do, at the athlete's time.
    public static func reminders(for sessions: [RemindableSession], hour: Int, minute: Int, now: Date, calendar: Calendar) -> [PlannedReminder] {
        guard let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) else { return [] }
        var seen: Set<Date> = []
        return sessions
            .sorted { $0.day < $1.day }
            .compactMap { session in
                let day = calendar.startOfDay(for: session.day)
                guard !seen.contains(day),
                      let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                      fire > now, fire <= horizon else { return nil }
                seen.insert(day)
                return PlannedReminder(sessionID: session.id, fireDate: fire)
            }
    }

    /// When to say a trial is about to become a paid plan: at 10 in the morning, two days before
    /// it does, or a day before for a trial too short for that. `nil` when there's no fair
    /// warning left to give.
    public static func trialEnding(expires: Date, now: Date, calendar: Calendar) -> Date? {
        for days in [2, 1] {
            guard let day = calendar.date(byAdding: .day, value: -days, to: expires),
                  let fire = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) else { continue }
            if fire > now, fire < expires { return fire }
        }
        return nil
    }
}
