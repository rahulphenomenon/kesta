import SwiftUI
import TrainingKit

/// A session in a list: day, machine, name, its shape and minutes on one line. The shape carries
/// the effort, so there's no separate meter.
struct SessionRow: View {
    let session: PlannedSession
    /// The day it is, so a session left undone reads as missed once its day has passed.
    var today = Calendar.current.startOfDay(for: .now)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let state = session.state(on: today)
        let isAhead = state == .today || state == .upcoming
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.medium))
        layout {
            DayLabel.text(for: session.date, short: true)
                .font(.numeral(.subheadline))
                .foregroundStyle(DayLabel.isToday(session.date) ? KestaColor.signal : KestaColor.inkMuted)
                .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? nil : 76, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Image(systemName: session.mode.symbol)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(width: 22)
                    .accessibilityLabel(Text(session.mode.name))
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(SessionCopy.name(for: session))
                        .font(.body)
                        .foregroundStyle(isAhead ? KestaColor.ink : KestaColor.inkMuted)
                        .strikethrough(state == .skipped)
                    // Said in words, never by shade alone.
                    if let word = state.word {
                        Text(word)
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                if state == .done {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityLabel(Text("Done"))
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
            HStack(alignment: .center, spacing: Spacing.medium) {
                StructureStrip(structure: session.structure)
                    .frame(width: ShapeSize.rowWidth, height: ShapeSize.row)
                    .opacity(isAhead ? 1 : (state == .done ? 0.45 : 0.2))
                    .accessibilityHidden(true)
                Text("\(session.displayMinutes)′")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(minWidth: 32, alignment: .trailing)
                    .accessibilityLabel(Text("\(session.displayMinutes) minutes"))
            }
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text("up to \(session.structure.peakEffort.name)"))
    }
}

extension PlannedSessionState {
    /// The word a row needs for a session that won't happen. The others show for themselves.
    var word: LocalizedStringResource? {
        switch self {
        case .missed: "missed"
        case .skipped: "skipped"
        case .done, .today, .upcoming: nil
        }
    }
}

/// Relative day names: "Today", "Tomorrow", or "Thu 19 Nov".
enum DayLabel {
    static func isToday(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDateInToday(date)
    }

    static func text(for date: Date, short: Bool = false, calendar: Calendar = .current) -> Text {
        if calendar.isDateInToday(date) { return Text("Today") }
        if calendar.isDateInTomorrow(date), !short { return Text("Tomorrow") }
        return short
            ? Text(date, format: .dateTime.weekday(.abbreviated).day())
            : Text(date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
    }
}

#Preview("Rows, every state") {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)
    let sessions = [(-3, PlannedStatus.completed), (-2, .planned), (-1, .skipped), (0, .planned), (2, .planned)].map { offset, status in
        PlannedSession(date: calendar.date(byAdding: .day, value: offset, to: today) ?? today, archetype: .norwegian4x4, mode: .indoorBike, structure: SessionBuilder.norwegian4x4(reps: 4), status: status)
    }
    VStack(spacing: 0) {
        ForEach(sessions) { SessionRow(session: $0) }
    }
    .padding()
    .background(KestaColor.ground)
}
