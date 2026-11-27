import CoachKit
import SwiftUI
import TrainingKit

/// The moment the plan appears: one big number (where you start, where the plan aims, and where
/// the number came from), then the whole plan as rows of session shapes, the coach's reason,
/// and this week.
struct PlanRevealView: View {
    let result: PlanResult
    let authorship: PlanAuthorship
    let onStart: () -> Void
    @State private var appeared = false

    private var block: TrainingBlock { result.block }
    private var firstWeek: PlanWeek? { block.weeks.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.huge) {
                FitnessHero(block: block)

                PlanScore(weeks: block.weeks)

                VStack(alignment: .leading, spacing: Spacing.large) {
                    CoachNote(text: authorship.reason, source: authorship.source)
                    ForEach(result.notes, id: \.self) { note in
                        Notice(symbol: note.symbol, text: note.message)
                    }
                }

                if let firstWeek {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text("This week")
                            .font(.headline)
                            .foregroundStyle(KestaColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(firstWeek.sessions.enumerated()), id: \.element.id) { index, session in
                                if index > 0 { Divider().overlay(KestaColor.hairline) }
                                SessionRow(session: session)
                            }
                        }
                    }
                }
            }
            .screenPadding()
            .padding(.top, Spacing.large)
            .padding(.bottom, Spacing.xLarge)
        }
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            PrimaryActionButton(title: "Start training", action: onStart)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }
}

/// The one big number: starting VO2 max, the target beside it, and the source under both.
private struct FitnessHero: View {
    let block: TrainingBlock
    @State private var shown = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let now = block.startingFitness.vo2Max.formatted(.number.precision(.fractionLength(1)))
        let target = block.targetVO2Max.formatted(.number.precision(.fractionLength(1)))
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text("Your plan")
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                // Counts up to the real value once; the settled number is always the measured one.
                CountingNumber(value: shown || reduceMotion ? block.startingFitness.vo2Max : 0)
                    .displayFont(size: dynamicTypeSize.isAccessibilitySize ? 72 : 96)
                    .foregroundStyle(KestaColor.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.9), value: shown)
                Text("vo2 max now · ml/kg/min")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }

            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: "arrow.right")
                    .font(.title3)
                    .foregroundStyle(KestaColor.inkMuted)
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(target)
                        .font(.figure(.title))
                        .foregroundStyle(KestaColor.ink)
                    Text("target in \(block.weeks.count) weeks")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(x: shown || reduceMotion ? 0 : -Spacing.large)
            .animation(reduceMotion ? nil : .kesta.delay(0.7), value: shown)

            Text(block.startingFitness.source.provenance)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Your plan. VO2 max now \(now). Target \(target) in \(block.weeks.count) weeks."))
        .accessibilityHint(Text(block.startingFitness.source.provenance))
        .onAppear { shown = true }
    }
}

/// A number that animates by counting through its values, one decimal place.
private struct CountingNumber: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(value.formatted(.number.precision(.fractionLength(1))))
    }
}

/// The whole block as a score: one row per week, each session drawn as its shape at a width
/// set by its length. Rows draw in once, top to bottom.
private struct PlanScore: View {
    let weeks: [PlanWeek]
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let longestWeek = max(weeks.map(\.totalSeconds).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("\(weeks.count) weeks")
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Spacing.small) {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                    if index == 0 || weeks[index - 1].phase != week.phase {
                        Text(week.phase.label)
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                            .padding(.top, index == 0 ? 0 : Spacing.small)
                            .accessibilityHidden(true)
                    }
                    WeekRow(week: week, longestWeek: longestWeek, labelWidth: dynamicTypeSize.isAccessibilitySize ? nil : Spacing.xxLarge)
                        .mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: drawn || reduceMotion ? 1 : 0, anchor: .leading)
                        }
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.45).delay(0.9 + Double(index) * 0.07), value: drawn)
                }
            }
        }
        .onAppear { drawn = true }
    }
}

private struct WeekRow: View {
    let week: PlanWeek
    let longestWeek: Int
    let labelWidth: CGFloat?

    var body: some View {
        HStack(alignment: .center, spacing: Spacing.medium) {
            Text(verbatim: "\(week.index + 1)")
                .font(.numeral(.subheadline))
                .foregroundStyle(week.index == 0 ? KestaColor.ink : KestaColor.inkMuted)
                .frame(width: labelWidth, alignment: .leading)
            GeometryReader { proxy in
                let gaps = Spacing.small * CGFloat(max(week.sessions.count - 1, 0))
                let usable = max(proxy.size.width - gaps, 0) * CGFloat(week.totalSeconds) / CGFloat(longestWeek)
                HStack(spacing: Spacing.small) {
                    ForEach(week.sessions) { session in
                        StructureStrip(structure: session.structure)
                            .frame(width: max(usable * CGFloat(session.structure.totalSeconds) / CGFloat(max(week.totalSeconds, 1)), 4))
                    }
                }
            }
            .frame(height: 22)
            Text(verbatim: "\(week.totalSeconds / 60)′")
                .font(.numeral(.footnote))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: Spacing.huge, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(week.isLighter
            ? "Week \(week.index + 1), lighter: \(week.sessions.count) sessions, \(week.totalSeconds / 60) minutes."
            : "Week \(week.index + 1): \(week.sessions.count) sessions, \(week.totalSeconds / 60) minutes."))
    }
}

extension Phase {
    /// The lowercase mono label over a phase's first week.
    var label: LocalizedStringResource {
        switch self {
        case .base: "base"
        case .build: "build"
        case .peak: "peak"
        }
    }
}

/// The coach's word on the plan, with where it came from.
struct CoachNote: View {
    let text: String
    let source: CoachSource

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(text)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            SourceBadge(source: source)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension VO2Source {
    /// Where the number came from, said plainly. The target is always framed as a target.
    var provenance: LocalizedStringResource {
        switch self {
        case .lab: "From your lab test. The target is what this plan aims for, not a promise."
        case .benchmark(.cooper12Minute): "From your 12-minute run. The target is what this plan aims for, not a promise."
        case .benchmark(.oneAndHalfMile): "From your 1.5-mile run. The target is what this plan aims for, not a promise."
        case .benchmark: "From your fitness test. The target is what this plan aims for, not a promise."
        case .appleHealth: "From Apple Health. The target is what this plan aims for, not a promise."
        case .heartRateRatio: "Estimated from your heart rates. The target is what this plan aims for, not a promise."
        case .nonExercise: "Estimated from your answers. A fitness test later makes it more accurate."
        }
    }
}

extension PlanNote {
    /// A glyph only where it carries meaning: the health hold. The others are words alone.
    var symbol: String? {
        switch self {
        case .intensityCappedForHealth: "stethoscope"
        case .startedAtBeginnerForSafety, .sessionTooShortForIntervals, .fewerDaysThanRecommended: nil
        }
    }

    var message: LocalizedStringResource {
        switch self {
        case .intensityCappedForHealth:
            "Every session stays at Steady or easier until you confirm your doctor has cleared you. You can change that in Settings."
        case .startedAtBeginnerForSafety:
            "Your plan starts gently and builds from there, which is safest for you."
        case .sessionTooShortForIntervals(let minutes):
            "Interval sessions need about \(minutes) minutes with warm-up and cool-down, so your sessions are easy ones for now. Allow more time to add intervals."
        case .fewerDaysThanRecommended(let recommended):
            "\(recommended) days a week suits your level. With fewer, progress is slower but still real."
        }
    }
}

// MARK: - Previews

@MainActor private func previewResult() -> (PlanResult, PlanAuthorship)? {
    let model = OnboardingModel(usesMetric: true)
    model.goal = .getFitter
    model.modes = [.outdoorRun, .rower]
    model.usualEffort = .moderate
    model.birthYear = "1990"
    model.sex = .female
    model.heightCm = "168"
    model.weight = "62"
    guard let profile = model.makeProfile() else { return nil }
    let fitness = FitnessEstimate.nonExercise(for: profile, on: .now)
    let result = RuleBasedPlanner().makeBlock(for: profile, fitness: fitness, startingOn: .now)
    let authorship = PlanAuthorship(source: .onDevice, reason: "Three days a week with one hard session to start, building to two by week four.", guidance: nil, promptVersion: 0)
    return (result, authorship)
}

#Preview("Reveal") {
    if let (result, authorship) = previewResult() {
        NavigationStack { PlanRevealView(result: result, authorship: authorship) {} }
    }
}

#Preview("Reveal, AX3") {
    if let (result, authorship) = previewResult() {
        NavigationStack { PlanRevealView(result: result, authorship: authorship) {} }
            .environment(\.dynamicTypeSize, .accessibility3)
    }
}
