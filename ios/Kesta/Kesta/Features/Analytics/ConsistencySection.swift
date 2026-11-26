import Charts
import SwiftUI
import TrainingKit

/// How the training is adding up: sessions done against those due, time trained, hard minutes
/// each week against the plan, the standout sessions and each machine's share.
struct ConsistencySection: View {
    let consistency: ProgressModel.Consistency
    let block: TrainingBlock
    /// Per-machine totals, when the records section isn't showing them.
    var showsMachines = true

    private var current: ProgressModel.WeekLoad? { consistency.weeks.first { $0.isCurrent } }

    private var done: Stat { Stat(value: "\(consistency.done)/\(consistency.due)", unit: "done so far") }
    private var thisWeek: Stat { Stat(value: "\(consistency.doneThisWeek)/\(consistency.plannedThisWeek)", unit: "this week") }
    private var trained: Stat { Stat(value: ProgressCopy.total(consistency.totalSeconds), unit: "trained") }
    private var hard: Stat { Stat(value: "\(consistency.hardSeconds / 60)", unit: "hard min") }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxLarge) {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                ProgressLabel(title: "sessions", trailing: current.map { "week \($0.index + 1) of \(consistency.weeks.count)" })
                if consistency.done == 0 {
                    Text("Nothing finished yet. Each session you finish adds up here.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // Two by two, so long totals like "15h 42m" never push a stat off the row; one
                    // column when even that doesn't fit, at the largest text sizes.
                    ViewThatFits(in: .horizontal) {
                        Grid(alignment: .leading, horizontalSpacing: Spacing.xLarge, verticalSpacing: Spacing.large) {
                            GridRow { done; thisWeek }
                            GridRow { trained; hard }
                        }
                        VStack(alignment: .leading, spacing: Spacing.medium) { done; thisWeek; trained; hard }
                    }
                }
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                ProgressLabel(title: "hard minutes a week", trailing: current.map { "this week \($0.doneHardMinutes) of \($0.plannedHardMinutes)" })
                WeeklyHardChart(weeks: consistency.weeks)
                    .frame(height: 120)
            }

            if consistency.longest != nil || consistency.hardest != nil {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    ProgressLabel(title: "best sessions")
                    VStack(spacing: 0) {
                        // One session can be both; it then shows once.
                        let same = consistency.hardest?.id == consistency.longest?.id
                        if let longest = consistency.longest {
                            let minutes = Int((Double(longest.record.activeSeconds) / 60).rounded())
                            NavigationLink(value: ReceiptLink(id: longest.id)) {
                                HighlightRow(label: same ? "longest, most hard minutes" : "longest", session: longest, planned: ProgressModel.planned(for: longest, in: block), value: "\(minutes)′", spokenValue: "\(minutes) minutes")
                            }
                            .buttonStyle(.plain)
                        }
                        if let hardest = consistency.hardest, !same {
                            Hairline()
                            let minutes = Int((Double(ProgressModel.hardSeconds(of: hardest.record)) / 60).rounded())
                            NavigationLink(value: ReceiptLink(id: hardest.id)) {
                                HighlightRow(label: "most hard minutes", session: hardest, planned: ProgressModel.planned(for: hardest, in: block), value: "\(minutes)′ hard", spokenValue: "\(minutes) hard minutes")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if showsMachines, !consistency.machines.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    ProgressLabel(title: "by machine")
                    VStack(spacing: 0) {
                        ForEach(Array(consistency.machines.enumerated()), id: \.element.id) { index, machine in
                            if index > 0 { Hairline() }
                            MachineRow(machine: machine)
                        }
                    }
                }
            }
        }
    }
}

/// Hard minutes each week: the plan as a faint track, what was done over it. This week in signal.
private struct WeeklyHardChart: View {
    let weeks: [ProgressModel.WeekLoad]
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Chart(weeks) { week in
            BarMark(x: .value("Week", label(week)), yStart: .value("Start", 0), yEnd: .value("Planned", week.plannedHardMinutes), width: .ratio(0.55))
                .foregroundStyle(KestaColor.surface)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2))
                .accessibilityHidden(true)
            BarMark(x: .value("Week", label(week)), yStart: .value("Start", 0), yEnd: .value("Done", grown ? week.doneHardMinutes : 0), width: .ratio(0.55))
                .foregroundStyle(week.isCurrent ? KestaColor.signal : EffortLevel.steady.color)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2))
                .accessibilityLabel(Text("Week \(week.index + 1)\(week.isCurrent ? Text(", this week") : Text(verbatim: ""))"))
                .accessibilityValue(Text("\(week.doneHardMinutes) of \(week.plannedHardMinutes) hard minutes"))
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                    .foregroundStyle(KestaColor.hairline)
                AxisValueLabel()
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkFaint)
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel()
                    .font(.unit)
                    .foregroundStyle(isCurrent(value.as(String.self)) ? KestaColor.ink : KestaColor.inkFaint)
            }
        }
        // Ten week labels share the width, so they stop growing past xxxLarge.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true } else { withAnimation(.kesta.delay(0.1)) { grown = true } }
        }
    }

    private func label(_ week: ProgressModel.WeekLoad) -> String {
        String(localized: "w\(week.index + 1)")
    }

    private func isCurrent(_ label: String?) -> Bool {
        guard let label, let week = weeks.first(where: { $0.isCurrent }) else { return false }
        return label == self.label(week)
    }
}

/// A standout session: what makes it stand out, its name and day, its shape and the number.
private struct HighlightRow: View {
    let label: LocalizedStringResource
    let session: CompletedSession
    let planned: PlannedSession
    let value: String
    let spokenValue: LocalizedStringResource
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .center, spacing: Spacing.medium) {
            AdaptiveRow(stacked: stacked) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(label)
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(SessionCopy.name(for: planned))
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(session.record.startedAt, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.numeral(.footnote))
                        .foregroundStyle(KestaColor.inkMuted)
                }
                if !stacked { Spacer(minLength: Spacing.small) }
                HStack(alignment: .center, spacing: Spacing.medium) {
                    StructureStrip(structure: session.record.planned)
                        .frame(width: 56, height: 18)
                        .accessibilityHidden(true)
                    Text(value)
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.ink)
                }
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(Text(label)): \(Text(SessionCopy.name(for: planned))), \(Text(session.record.startedAt, format: .dateTime.weekday(.wide).day().month(.wide)))"))
        .accessibilityValue(Text(spokenValue))
        .accessibilityHint(Text("Opens the session"))
    }
}

/// One machine's share: sessions, time and, outdoors, distance.
private struct MachineRow: View {
    let machine: ProgressModel.MachineTotal
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: machine.mode.symbol)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
                .frame(width: 22)
                .accessibilityHidden(true)
            AdaptiveRow(stacked: stacked) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(machine.mode.name)
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    detail
                        .font(.numeral(.footnote))
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !stacked { Spacer(minLength: Spacing.small) }
                Text(ProgressCopy.total(machine.seconds))
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
            }
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(machine.mode.name))
        .accessibilityValue(Text(spokenValue))
    }

    /// "15 sessions · 121.4 km".
    private var detail: Text {
        let count = Text(AttributedString(localized: "^[\(machine.sessions) session](inflect: true)"))
        guard let meters = machine.meters else { return count }
        let distance = RouteFormat.distance(meters)
        return Text("\(count) · \(distance.value) \(Text(distance.unit))")
    }

    private var spokenValue: LocalizedStringResource {
        let time = Duration.seconds(machine.seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        if let meters = machine.meters {
            let distance = RouteFormat.distance(meters)
            return "\(machine.sessions) sessions, \(time), \(distance.value) \(String(localized: distance.unit))"
        }
        return "\(machine.sessions) sessions, \(time)"
    }
}

#Preview("Hard minutes a week") {
    let weeks = (0..<8).map { index in
        ProgressModel.WeekLoad(index: index, plannedHardMinutes: 20 + index * 2, doneHardMinutes: index < 3 ? 18 + index * 2 : (index == 3 ? 8 : 0), isCurrent: index == 3, isFuture: index > 3)
    }
    WeeklyHardChart(weeks: weeks)
        .frame(height: 120)
        .padding()
        .background(KestaColor.ground)
}

#Preview("By machine") {
    VStack(spacing: 0) {
        MachineRow(machine: ProgressModel.MachineTotal(mode: .outdoorRun, sessions: 15, seconds: 32_160, meters: 112_100))
        Hairline()
        MachineRow(machine: ProgressModel.MachineTotal(mode: .indoorBike, sessions: 1, seconds: 2_400, meters: nil))
    }
    .padding()
    .background(KestaColor.ground)
}
