import Charts
import SwiftUI
import TrainingKit

/// VO2 max over the block: the latest value as the screen's one big number, every estimate as a
/// point with its source, and the block's target as a dashed line. Only recorded estimates are
/// drawn; the line never runs past the last one.
struct FitnessSection: View {
    let points: [FitnessEstimate]
    let headline: FitnessHeadline
    let target: Double
    let block: TrainingBlock
    let nextTest: PlannedSession?
    /// Where the measured trend points by the block's end. `nil` until there are enough values.
    var projection: FitnessTrend.Projection?

    private var current: FitnessEstimate { points.last ?? block.startingFitness }
    /// The earlier value the latest one can be compared with: measured the same way. An estimate
    /// from answers and a fitness test can differ without anything having changed.
    private var first: FitnessEstimate? {
        switch headline {
        case .changed(let first, let latest), .steady(let first, let latest): latest == current ? first : nil
        case .estimated, .measured: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.large) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(ProgressCopy.vo2(current.vo2Max))
                        .displayFont(size: 88)
                        .foregroundStyle(KestaColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(value: current.vo2Max))
                    Text("vo2 max · ml/kg/min")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                StatRow {
                    if let first {
                        Stat(value: ProgressCopy.change(current.vo2Max - first.vo2Max), unit: "since \(first.measuredAt.formatted(ProgressCopy.shortDate).lowercased())")
                    }
                    Stat(value: ProgressCopy.vo2(target), unit: targetUnit)
                }
                Text("\(Text(current.source.sentence)), \(Text(current.measuredAt, format: ProgressCopy.shortDate)).")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("VO2 max \(ProgressCopy.vo2(current.vo2Max)). \(Text(current.source.sentence)), \(Text(current.measuredAt, format: ProgressCopy.shortDate))."))
            .accessibilityValue(changeText)

            VStack(alignment: .leading, spacing: Spacing.medium) {
                FitnessChart(points: points, target: target, start: chartStart, end: chartEnd, nextTest: nextTest?.date, projection: projection, goalDate: block.endDate)
                    .frame(height: 200)
                if let projection {
                    ProjectionLine(projection: projection, target: target)
                }
                if let nextLine {
                    Text(nextLine)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if points.count > 1 {
                estimateRows
            }
        }
    }

    /// "target by 4 feb", the block's last day.
    private var targetUnit: LocalizedStringResource {
        guard let end = block.endDate else { return "target" }
        return "target by \(end.formatted(ProgressCopy.shortDate).lowercased())"
    }

    private var changeText: Text {
        guard let first else { return Text("Target \(ProgressCopy.vo2(target))") }
        return Text("\(ProgressCopy.change(current.vo2Max - first.vo2Max)) since \(Text(first.measuredAt, format: ProgressCopy.shortDate)). Target \(ProgressCopy.vo2(target)).")
    }

    /// When the next point will come from.
    private var nextLine: LocalizedStringResource? {
        let starts = points.count == 1
        guard let nextTest, let test = nextTest.benchmark else {
            return starts ? "This is where your plan starts. A fitness test adds the next point." : nil
        }
        let name = String(localized: test.title).lowercased()
        if Calendar.current.isDateInToday(nextTest.date) {
            return starts ? "This is where your plan starts. Today's \(name) adds the next point." : "Today's \(name) adds the next point."
        }
        if Calendar.current.isDateInTomorrow(nextTest.date) {
            return starts ? "This is where your plan starts. Tomorrow's \(name) adds the next point." : "Tomorrow's \(name) adds the next point."
        }
        let day = nextTest.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return starts
            ? "This is where your plan starts. Your \(name) on \(day) adds the next point."
            : "Your next \(name), on \(day), adds the next point."
    }

    /// Newest first, one hairline row each.
    private var estimateRows: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            ProgressLabel(title: "every estimate")
            VStack(spacing: 0) {
                ForEach(Array(points.reversed().enumerated()), id: \.offset) { index, estimate in
                    if index > 0 { Hairline() }
                    EstimateRow(estimate: estimate, isCurrent: index == 0)
                }
            }
        }
    }

    /// The whole block, with a few days either side so the end points aren't cut.
    private var chartStart: Date {
        let start = min(block.startDate, points.first?.measuredAt ?? block.startDate)
        return Calendar.current.date(byAdding: .day, value: -3, to: start) ?? start
    }

    private var chartEnd: Date {
        let blockEnd = block.endDate ?? Calendar.current.date(byAdding: .day, value: block.weeks.count * 7, to: block.startDate) ?? block.startDate
        let end = max(blockEnd, points.last?.measuredAt ?? blockEnd)
        return Calendar.current.date(byAdding: .day, value: 3, to: end) ?? end
    }
}

/// The projection in words: the value, its range, and what it rests on.
private struct ProjectionLine: View {
    let projection: FitnessTrend.Projection
    let target: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text("On this trend, about \(ProgressCopy.vo2(projection.value)) by \(Text(projection.date, format: ProgressCopy.shortDate)), likely \(ProgressCopy.vo2(projection.low)) to \(ProgressCopy.vo2(projection.high)).")
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(basis)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var basis: LocalizedStringResource {
        let change = ProgressCopy.change(projection.weeklyChange)
        if projection.limited {
            return "From the trend of your last \(projection.pointsUsed) measured values, capped at \(change) a week, about the fastest gain studies report. A projection, not a promise."
        }
        return "From the trend of your last \(projection.pointsUsed) measured values: \(change) a week. A projection, not a promise."
    }
}

private struct EstimateRow: View {
    let estimate: FitnessEstimate
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        AdaptiveRow(stacked: stacked) {
            Text(estimate.measuredAt, format: ProgressCopy.shortDate)
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : 72, alignment: .leading)
            Text(estimate.source.rowLabel)
                .font(.body)
                .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !stacked { Spacer(minLength: Spacing.small) }
            Text(ProgressCopy.vo2(estimate.vo2Max))
                .font(.numeral(.body))
                .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The estimates as points joined by a line, over the whole block. The plot draws in once from
/// the left; still with Reduce Motion. Dragging across it reads the nearest value, with its date
/// and where it came from. VoiceOver steps through the points, and the rows below list them.
struct FitnessChart: View {
    let points: [FitnessEstimate]
    let target: Double
    let start: Date
    let end: Date
    let nextTest: Date?
    var projection: FitnessTrend.Projection?
    /// The block's last day. With a single estimate and no projection, a faint dashed path runs
    /// from it to the target there: the plan's goal, not a forecast.
    var goalDate: Date?
    @State private var drawn = false
    /// Where the finger is, while it's on the chart.
    @State private var scrubbed: Date?

    /// The value nearest the finger.
    private var selected: FitnessEstimate? {
        guard let scrubbed, points.count > 1 else { return nil }
        return points.min { abs($0.measuredAt.timeIntervalSince(scrubbed)) < abs($1.measuredAt.timeIntervalSince(scrubbed)) }
    }

    private var goalPath: (from: FitnessEstimate, to: Date)? {
        guard points.count == 1, projection == nil, let last = points.last, let goalDate, goalDate > last.measuredAt else { return nil }
        return (last, goalDate)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Chart {
            RuleMark(y: .value("Target", target))
                .foregroundStyle(KestaColor.inkMuted)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading, spacing: Spacing.xSmall) {
                    Text("target")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                .accessibilityLabel(Text("Target"))
                .accessibilityValue(Text(ProgressCopy.vo2(target)))

            // Where the next point will come from: a day, never a value.
            if let nextTest, nextTest > (points.last?.measuredAt ?? .distantPast) {
                RuleMark(x: .value("Next test", nextTest))
                    .foregroundStyle(KestaColor.inkFaint)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    // The label sits on whichever side has room, so the plot's edges never cut it.
                    .annotation(position: nextTest.timeIntervalSince(start) > end.timeIntervalSince(start) / 2 ? .leading : .trailing, alignment: .top, spacing: Spacing.xSmall) {
                        Text("next test")
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                    .accessibilityLabel(Text("Next fitness test"))
                    .accessibilityValue(Text(nextTest, format: ProgressCopy.shortDate))
            }

            // The projection: a cone from the latest value to the range at the block's end, and
            // a dashed line through its middle. Drawn only from measured values.
            if let projection, let last = points.last {
                AreaMark(x: .value("Date", last.measuredAt), yStart: .value("Low", last.vo2Max), yEnd: .value("High", last.vo2Max))
                    .foregroundStyle(KestaColor.surface)
                    .accessibilityHidden(true)
                AreaMark(x: .value("Date", projection.date), yStart: .value("Low", projection.low), yEnd: .value("High", projection.high))
                    .foregroundStyle(KestaColor.surface)
                    .accessibilityHidden(true)
                LineMark(x: .value("Date", last.measuredAt), y: .value("VO2 max", last.vo2Max), series: .value("Series", "projection"))
                    .foregroundStyle(KestaColor.inkMuted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
                LineMark(x: .value("Date", projection.date), y: .value("VO2 max", projection.value), series: .value("Series", "projection"))
                    .foregroundStyle(KestaColor.inkMuted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityLabel(Text("Projection"))
                    .accessibilityValue(Text("\(ProgressCopy.vo2(projection.value)), from \(ProgressCopy.vo2(projection.low)) to \(ProgressCopy.vo2(projection.high)), \(Text(projection.date, format: ProgressCopy.shortDate))"))
            }

            // One estimate: the path to the goal, and a soft halo so the start reads as a start.
            if let goalPath {
                LineMark(x: .value("Date", goalPath.from.measuredAt), y: .value("VO2 max", goalPath.from.vo2Max), series: .value("Series", "goal"))
                    .foregroundStyle(KestaColor.inkFaint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
                    .accessibilityHidden(true)
                LineMark(x: .value("Date", goalPath.to), y: .value("VO2 max", target), series: .value("Series", "goal"))
                    .foregroundStyle(KestaColor.inkFaint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", goalPath.to), y: .value("VO2 max", target))
                    .symbol(Circle().strokeBorder(lineWidth: 1.5))
                    .symbolSize(70)
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", goalPath.from.measuredAt), y: .value("VO2 max", goalPath.from.vo2Max))
                    .symbolSize(520)
                    .foregroundStyle(KestaColor.ink.opacity(0.12))
                    .accessibilityHidden(true)
            }

            ForEach(Array(points.enumerated()), id: \.offset) { index, estimate in
                LineMark(x: .value("Date", estimate.measuredAt), y: .value("VO2 max", estimate.vo2Max), series: .value("Series", "measured"))
                    .foregroundStyle(KestaColor.inkMuted)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                let isCurrent = index == points.count - 1
                // Apple Health's weekly values are small dots without labels, so tests stand out.
                let labelled = isCurrent || estimate.source != .appleHealth || points.count <= 4
                PointMark(x: .value("Date", estimate.measuredAt), y: .value("VO2 max", estimate.vo2Max))
                    .symbolSize(isCurrent ? 90 : (labelled ? 40 : 16))
                    .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
                    // Labels lean inward at the ends, so the plot's edges never cut them.
                    .annotation(position: .top, alignment: index == 0 ? .leading : (isCurrent ? .trailing : .center), spacing: Spacing.xSmall) {
                        // The reading under the finger says it instead.
                        if labelled, selected == nil {
                            Text(estimate.source.chartLabel)
                                .font(.unit)
                                .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
                                .fixedSize()
                        }
                    }
                    .accessibilityLabel(Text("\(Text(estimate.measuredAt, format: ProgressCopy.shortDate)), \(Text(estimate.source.rowLabel))"))
                    .accessibilityValue(Text(ProgressCopy.vo2(estimate.vo2Max)))
            }

            scrubMarks
        }
        .chartXSelection(value: $scrubbed)
        .sensoryFeedback(.selection, trigger: selected) { _, new in new != nil }
        .chartXScale(domain: start...end)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: ProgressCopy.shortDate, centered: false)
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                    .foregroundStyle(KestaColor.hairline)
                AxisValueLabel()
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .chartPlotStyle { plot in
            plot.mask(alignment: .leading) {
                Rectangle().scaleEffect(x: drawn ? 1 : 0, anchor: .leading)
            }
        }
        // Axis labels share the width of the plot, so they stop growing past xxxLarge; the
        // estimates are also listed as rows below, which keep growing.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear {
            guard !drawn else { return }
            if reduceMotion {
                drawn = true
            } else {
                withAnimation(.easeOut(duration: 0.9).delay(0.15)) { drawn = true }
            }
        }
    }

    /// The nearest value's line, point and reading, while a finger is on the chart.
    @ChartContentBuilder
    private var scrubMarks: some ChartContent {
        if let selected {
            RuleMark(x: .value("Date", selected.measuredAt))
                .foregroundStyle(KestaColor.ink)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                    Reading(estimate: selected)
                }
                .accessibilityHidden(true)
            PointMark(x: .value("Date", selected.measuredAt), y: .value("VO2 max", selected.vo2Max))
                .symbolSize(90)
                .foregroundStyle(KestaColor.ink)
                .accessibilityHidden(true)
        }
    }

    /// The value under the finger: the number, where it came from, and when.
    private struct Reading: View {
        let estimate: FitnessEstimate

        var body: some View {
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(ProgressCopy.vo2(estimate.vo2Max))
                    .font(.numeral(.headline))
                    .foregroundStyle(KestaColor.ink)
                Text("\(Text(estimate.source.chartLabel)) · \(estimate.measuredAt.formatted(ProgressCopy.shortDate).lowercased())")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .fixedSize()
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.xSmall)
            .background(KestaColor.raised, in: .rect(cornerRadius: Radius.small))
        }
    }

    /// Room around the values and the target, so labels clear the edges.
    private var yDomain: ClosedRange<Double> {
        let values: [Double] = points.map(\.vo2Max) + [target] + (projection.map { [$0.low, $0.high] } ?? [])
        let low = (values.min() ?? target) - 3
        let high = (values.max() ?? target) + 3
        return low.rounded(.down)...high.rounded(.up)
    }
}

#Preview("Fitness, two tests") {
    let start = Calendar.current.date(byAdding: .day, value: -40, to: .now) ?? .now
    let points = [
        FitnessEstimate(vo2Max: 38.4, source: .nonExercise, measuredAt: start),
        FitnessEstimate(vo2Max: 40.2, source: .benchmark(.cooper12Minute), measuredAt: Calendar.current.date(byAdding: .day, value: 2, to: start) ?? start),
        FitnessEstimate(vo2Max: 42.0, source: .benchmark(.cooper12Minute), measuredAt: .now),
    ]
    ScrollView {
        FitnessChart(points: points, target: 43, start: start, end: Calendar.current.date(byAdding: .day, value: 56, to: start) ?? start, nextTest: nil)
            .frame(height: 200)
            .padding()
    }
    .background(KestaColor.ground)
}
