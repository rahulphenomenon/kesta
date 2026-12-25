import Foundation
import ProductKit
import Testing

struct ReminderPlannerTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 3) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    @Test func oneADayAtTheChosenTime() {
        let first = RemindableSession(id: UUID(), day: date(2))
        let second = RemindableSession(id: UUID(), day: date(2))
        let third = RemindableSession(id: UUID(), day: date(4))
        let reminders = ReminderPlanner.reminders(for: [third, first, second], hour: 7, minute: 30, now: date(1, 12), calendar: calendar)
        #expect(reminders.map(\.fireDate) == [date(2, 7, 30), date(4, 7, 30)])
        #expect(reminders.first?.sessionID == first.id)
    }

    @Test func skipsWhatHasPassedAndWhatIsFarOff() {
        let sessions = [1, 2, 15, 16, 30].map { RemindableSession(id: UUID(), day: date($0)) }
        let reminders = ReminderPlanner.reminders(for: sessions, hour: 7, minute: 0, now: date(1, 8), calendar: calendar)
        #expect(reminders.map(\.fireDate) == [date(2, 7), date(15, 7)])
    }

    /// The clocks go forward on 28 March 2027; the reminder stays at the same clock time.
    @Test func keepsClockTimeAcrossDaylightSaving() {
        let sessions = [27, 28, 29].map { RemindableSession(id: UUID(), day: date($0)) }
        let reminders = ReminderPlanner.reminders(for: sessions, hour: 7, minute: 0, now: date(26, 12), calendar: calendar)
        #expect(reminders.map { calendar.component(.hour, from: $0.fireDate) } == [7, 7, 7])
    }

    @Test func warnsBeforeATrialCharges() {
        #expect(ReminderPlanner.trialEnding(expires: date(8, 15), now: date(1, 15), calendar: calendar) == date(6, 10))
        // Too late for two days' notice.
        #expect(ReminderPlanner.trialEnding(expires: date(8, 15), now: date(6, 11), calendar: calendar) == date(7, 10))
        #expect(ReminderPlanner.trialEnding(expires: date(8, 15), now: date(7, 11), calendar: calendar) == nil)
    }
}
