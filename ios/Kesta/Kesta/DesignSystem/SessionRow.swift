import SwiftUI
import TrainingKit

/// A session in a list: when, what, how long and how hard, over its interval profile.
struct SessionRow: View {
    let session: PlannedSession
    var animated = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Spacing.small) {
            AdaptiveRow(stacked: stacked) {
                DayLabel.text(for: session.date)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DayLabel.isToday(session.date) ? KestaColor.coach : KestaColor.inkMuted)
                if !stacked { Spacer() }
                Text("\(session.structure.totalMinutes) min")
                    .font(.notation(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            }
            AdaptiveRow(stacked: stacked) {
                Text(SessionCopy.name(for: session))
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                if !stacked { Spacer() }
                EffortTag(level: session.structure.peakEffort)
            }
            StructureStrip(structure: session.structure, animated: animated)
                .frame(height: 22)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }
}

/// An effort level as a marker dot plus its word, never colour alone.
struct EffortTag: View {
    let level: EffortLevel

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            Circle()
                .fill(level.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(level.name)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
        }
    }
}

/// Relative day names: "Today", "Tomorrow", or "Thu 19 Nov".
enum DayLabel {
    static func isToday(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDateInToday(date)
    }

    static func text(for date: Date, calendar: Calendar = .current) -> Text {
        if calendar.isDateInToday(date) { return Text("Today") }
        if calendar.isDateInTomorrow(date) { return Text("Tomorrow") }
        return Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
