import SwiftUI
import TrainingKit

/// A session in a list: day, machine, name, its shape and minutes on one line. The shape carries
/// the effort, so there's no separate meter.
struct SessionRow: View {
    let session: PlannedSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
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
                Text(SessionCopy.name(for: session))
                    .font(.body)
                    .foregroundStyle(session.status == .planned ? KestaColor.ink : KestaColor.inkMuted)
                    .strikethrough(session.status == .skipped)
                if session.status == .completed {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityLabel(Text("Done"))
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
            HStack(alignment: .center, spacing: Spacing.medium) {
                StructureStrip(structure: session.structure)
                    .frame(width: 56, height: 18)
                    .opacity(session.status == .planned ? 1 : 0.45)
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

/// An effort level as five small bars filled up to its level, always beside or labelled by its
/// word for VoiceOver. Never colour alone.
struct EffortMeter: View {
    let level: EffortLevel
    var showsName = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(EffortLevel.allCases, id: \.self) { step in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(step <= level ? KestaColor.ink : KestaColor.hairline)
                        .frame(width: 3, height: 4 + CGFloat(step.rawValue) * 2)
                }
            }
            .accessibilityHidden(true)
            if showsName {
                Text(level.name)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(level.name))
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
