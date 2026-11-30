import Charts
import SwiftUI
import TrainingKit

/// What the heart says about conditioning, from Apple Health: resting heart rate, and how far
/// heart rate drops in the minute after a workout. Both are measured by a watch; Kesta only
/// averages them.
struct HealthTrendsSection: View {
    let restingHeartRate: [MeasuredTrend.Sample]
    let heartRateRecovery: [MeasuredTrend.Sample]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            if !restingHeartRate.isEmpty {
                TrendBlock(
                    title: "resting heart rate",
                    samples: restingHeartRate,
                    unit: "bpm",
                    explanation: "It usually drifts down as aerobic fitness builds. Sleep, stress and illness move it too, so the trend matters more than any one day.",
                    lowerIsBetter: true
                )
            }
            if !heartRateRecovery.isEmpty {
                TrendBlock(
                    title: "heart-rate recovery",
                    samples: heartRateRecovery,
                    unit: "bpm in 1 min",
                    explanation: "How far your heart rate falls in the minute after a workout ends. A bigger drop tends to come with better fitness.",
                    lowerIsBetter: false
                )
            }
            Text("From Apple Health, as your watch measured them.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
        }
    }
}

private struct TrendBlock: View {
    let title: LocalizedStringResource
    let samples: [MeasuredTrend.Sample]
    let unit: LocalizedStringResource
    let explanation: LocalizedStringResource
    let lowerIsBetter: Bool

    var body: some View {
        let change = MeasuredTrend.change(in: samples)
        let weekly = MeasuredTrend.weekly(samples, weeks: 12)
        let latest = samples.max { $0.date < $1.date }
        VStack(alignment: .leading, spacing: Spacing.small) {
            ProgressLabel(title: title, trailing: latest.map { "latest \($0.date.formatted(ProgressCopy.shortDate).lowercased())" })
            StatRow {
                if let change {
                    Stat(value: "\(Int(change.recent.rounded()))", unit: "\(String(localized: unit)) · 4-week average")
                    Stat(value: ProgressCopy.change(change.difference), unit: "vs the 4 weeks before")
                } else if let latest {
                    Stat(value: "\(Int(latest.value.rounded()))", unit: unit)
                }
            }
            if weekly.count > 1 {
                Chart(weekly, id: \.date) { week in
                    LineMark(x: .value("Week", week.date), y: .value("Value", week.value))
                        .foregroundStyle(KestaColor.inkMuted)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Week", week.date), y: .value("Value", week.value))
                        .symbolSize(16)
                        .foregroundStyle(KestaColor.ink)
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 2)) { _ in
                        AxisValueLabel()
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkFaint)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 56)
                .accessibilityHidden(true)
            }
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// This week's easy and hard time, against the plan's 80/20 aim (docs/TRAINING.md §3).
struct TrainingMixSection: View {
    let split: IntensitySplit

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            ProgressLabel(title: "easy and hard · this week", trailing: split.easyShare.map { "\(Int(($0 * 100).rounded()))% easy" })
            if split.totalSeconds == 0 {
                Text("Nothing yet this week. The plan aims for 80% easy.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            StatRow {
                Stat(value: "\(split.easySeconds / 60)", unit: "easy min")
                Stat(value: "\(split.hardSeconds / 60)", unit: "hard min")
            }
            MixBar(split: split)
                .frame(height: ShapeSize.row)
                .accessibilityHidden(true)
            Text("Easy counts Recovery, Easy and Steady, the efforts you can still talk through. Zone 2 is Easy. The plan aims for about 80% easy, 20% hard.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Easy time and hard time as one bar, the hard part as tall and pale as hard work is drawn.
private struct MixBar: View {
    let split: IntensitySplit

    var body: some View {
        GeometryReader { geometry in
            let total = max(split.totalSeconds, 1)
            let easyWidth = geometry.size.width * CGFloat(split.easySeconds) / CGFloat(total)
            HStack(alignment: .bottom, spacing: split.easySeconds > 0 && split.hardSeconds > 0 ? Spacing.xxSmall : 0) {
                Rectangle()
                    .fill(EffortLevel.easy.color)
                    .frame(width: max(easyWidth - Spacing.xxSmall, 0), height: geometry.size.height * EffortLevel.easy.profileHeight)
                Rectangle()
                    .fill(EffortLevel.hard.color)
                    .frame(height: geometry.size.height * EffortLevel.hard.profileHeight)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .clipShape(.rect(cornerRadius: Radius.small / 4))
            .opacity(split.totalSeconds > 0 ? 1 : 0.3)
        }
    }
}

/// Asks Apple Health for what Progress reads, the first time or when Kesta reads more.
struct HealthAccessRow: View {
    let health: HealthService
    let onGranted: () async -> Void

    var body: some View {
        Button {
            Task {
                await health.requestAccess()
                await onGranted()
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: "heart.text.square")
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text("Add your Apple Health history")
                        .font(.body.weight(.medium))
                        .foregroundStyle(KestaColor.ink)
                    Text("VO2 max from your watch, resting heart rate, and records from workouts in other apps. Kesta only reads them.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KestaColor.inkFaint)
                    .accessibilityHidden(true)
            }
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
