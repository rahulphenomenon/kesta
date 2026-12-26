import SwiftUI

/// Keeps a screen on the right day. A tab can stay open for days, so "today" is state that moves
/// at midnight, after a change of time zone, and whenever Kesta comes back to the front.
private struct CurrentDay: ViewModifier {
    @Binding var today: Date
    let onChange: (_ old: Date, _ new: Date) -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task {
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in true }) {
                    refresh()
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { refresh() }
            }
    }

    private func refresh() {
        let new = Calendar.current.startOfDay(for: .now)
        guard new != today else { return }
        let old = today
        today = new
        onChange(old, new)
    }
}

extension View {
    /// Moves `today` (a start of day) on when the day changes, and says so.
    func currentDay(_ today: Binding<Date>, onChange: @escaping (_ old: Date, _ new: Date) -> Void = { _, _ in }) -> some View {
        modifier(CurrentDay(today: today, onChange: onChange))
    }
}
