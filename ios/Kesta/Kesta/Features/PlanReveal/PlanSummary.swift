import CoachKit
import SwiftUI
import TrainingKit

// The plan in words, for the plan card Kai sends at the end of onboarding: how the block builds,
// what each phase is for, where the starting number came from, and the plan's notes.

/// A number that animates by counting through its values, one decimal place.
struct CountingNumber: View, Animatable {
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
struct HowItBuilds: View {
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
            Text(amount(sessions: perWeek, minutes: minutes))
                .font(.numeral(.footnote))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    /// "3–4 sessions · 90–150 min a week", as whole sentences, so each can be translated.
    private func amount(sessions: [Int], minutes: [Int]) -> LocalizedStringResource {
        guard let least = sessions.min(), let most = sessions.max(), let shortest = minutes.min(), let longest = minutes.max() else { return "" }
        let time = shortest == longest ? "\(shortest)" : "\(shortest)–\(longest)"
        return least == most
            ? "\(most) sessions · \(time) min a week"
            : "\(least)–\(most) sessions · \(time) min a week"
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
            "Every session stays at Steady or easier until you confirm your doctor has cleared you. You can change that in Settings, under Health and body."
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

#Preview("Plan card") {
    if let (result, _) = previewResult() {
        ScrollView { PlanCard(block: result.block).padding() }
            .background(KestaColor.ground)
    }
}

#Preview("Plan card, AX3") {
    if let (result, _) = previewResult() {
        ScrollView { PlanCard(block: result.block).padding() }
            .background(KestaColor.ground)
            .dynamicTypeSize(.accessibility3)
    }
}
