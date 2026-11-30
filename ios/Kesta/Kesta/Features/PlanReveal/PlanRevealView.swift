import CoachKit
import SwiftUI
import TrainingKit

/// The moment the plan appears: one big number (where you start, where the plan aims, and where
/// the number came from), the coach's reason, the first week by name, and how the block builds.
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

                VStack(alignment: .leading, spacing: Spacing.large) {
                    CoachNote(text: authorship.reason, source: authorship.source)
                    ForEach(result.notes, id: \.self) { note in
                        Notice(symbol: note.symbol, text: note.message)
                    }
                }

                if let firstWeek {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text("Your first week")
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

                HowItBuilds(weeks: block.weeks)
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

/// How the block builds, in words: each phase with its weeks, the sessions that define it, and
/// how much training a week holds. Names, not shapes, so it reads at a glance.
private struct HowItBuilds: View {
    let weeks: [PlanWeek]

    private struct Stage: Identifiable {
        let phase: Phase
        let weeks: [PlanWeek]
        var id: Int { weeks.first?.index ?? 0 }
    }

    private var stages: [Stage] {
        var stages: [Stage] = []
        for week in weeks {
            if let last = stages.last, last.phase == week.phase {
                stages[stages.count - 1] = Stage(phase: last.phase, weeks: last.weeks + [week])
            } else {
                stages.append(Stage(phase: week.phase, weeks: [week]))
            }
        }
        return stages
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("How it builds over \(weeks.count) weeks")
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                    if index > 0 { Divider().overlay(KestaColor.hairline) }
                    StageRow(phase: stage.phase, weeks: stage.weeks)
                }
            }
        }
    }
}

private struct StageRow: View {
    let phase: Phase
    let weeks: [PlanWeek]

    /// The phase's key sessions by name, hardest work first, without repeats.
    private var keySessions: [String] {
        var seen = Set<String>()
        let sessions = weeks.flatMap(\.sessions)
            .filter { $0.isHard || $0.benchmark != nil }
            .sorted { $0.structure.hardSeconds > $1.structure.hardSeconds }
        var names: [String] = []
        for session in sessions {
            let name = String(localized: SessionCopy.name(for: session))
            if seen.insert(name).inserted { names.append(name) }
            if names.count == 3 { break }
        }
        return names
    }

    var body: some View {
        let first = (weeks.first?.index ?? 0) + 1
        let last = (weeks.last?.index ?? 0) + 1
        let minutes = weeks.map { $0.totalSeconds / 60 }
        let perWeek = weeks.map(\.sessions.count)
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(alignment: .firstTextBaseline) {
                Text(phase.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                Spacer(minLength: Spacing.small)
                Text(first == last ? "Week \(first)" : "Weeks \(first)–\(last)")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            }
            Text(phase.purpose)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !keySessions.isEmpty {
                Text(ListFormatter.localizedString(byJoining: keySessions))
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(range(perWeek, unit: "sessions") + " · " + range(minutes, unit: "min") + String(localized: " a week"))
                .font(.numeral(.footnote))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    private func range(_ values: [Int], unit: String) -> String {
        guard let low = values.min(), let high = values.max() else { return "" }
        let unitText = unit == "min" ? String(localized: "min") : String(localized: "sessions")
        return low == high ? "\(low) \(unitText)" : "\(low)–\(high) \(unitText)"
    }
}

extension Phase {
    var title: LocalizedStringResource {
        switch self {
        case .base: "Base"
        case .build: "Build"
        case .peak: "Peak"
        }
    }

    /// What the phase does, in one plain line.
    var purpose: LocalizedStringResource {
        switch self {
        case .base: "Mostly easy aerobic work, with your first intervals to learn the efforts."
        case .build: "Harder intervals near your ceiling, where VO2 max goes up."
        case .peak: "The hardest work of the block, to bring your fitness to its peak."
        }
    }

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
