import CoachKit
import SwiftUI
import TrainingKit

/// The moment the plan appears: where you start, where you're aiming, and this week's sessions,
/// with the first one ready today when today is a training day.
struct PlanRevealView: View {
    let result: PlanResult
    let authorship: PlanAuthorship
    let onStart: () -> Void
    @State private var appeared = false

    private var block: TrainingBlock { result.block }
    private var firstWeek: PlanWeek? { block.weeks.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text("Your plan is ready")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(KestaColor.ink)
                    Text(summary)
                        .font(.title3)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                CoachNote(text: authorship.reason, source: authorship.source)

                FitnessCard(block: block)

                if !result.notes.isEmpty {
                    VStack(spacing: Spacing.medium) {
                        ForEach(result.notes, id: \.self) { note in
                            Notice(symbol: note.symbol, text: note.message)
                        }
                    }
                }

                if let firstWeek {
                    VStack(alignment: .leading, spacing: Spacing.medium) {
                        Text("This week")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(KestaColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(firstWeek.sessions.enumerated()), id: \.element.id) { index, session in
                                if index > 0 { Divider().overlay(KestaColor.hairline) }
                                SessionRow(session: session, animated: true)
                            }
                        }
                        .padding(.horizontal, Spacing.large)
                        .background(KestaColor.panel, in: .rect(cornerRadius: 16))
                    }
                }
            }
            .padding(.horizontal, Spacing.large)
            .padding(.bottom, Spacing.xLarge)
        }
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            PrimaryActionButton(title: "Start training", action: onStart)
        }
        .navigationBarBackButtonHidden()
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }

    private var summary: LocalizedStringResource {
        let perWeek = firstWeek?.sessions.count ?? 0
        return "\(block.weeks.count) weeks, \(perWeek) sessions a week, on the days you chose."
    }
}

/// The coach's word on the plan, with where it came from.
struct CoachNote: View {
    let text: String
    let source: CoachSource

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(text)
                .font(.body.weight(.medium))
                .foregroundStyle(KestaColor.coach)
                .fixedSize(horizontal: false, vertical: true)
            SourceBadge(source: source)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Starting fitness with its honest source, and the block's target.
private struct FitnessCard: View {
    let block: TrainingBlock

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    Text("Cardio fitness now")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
                        Text(block.startingFitness.vo2Max.formatted(.number.precision(.fractionLength(1))))
                            .font(.notation(.largeTitle))
                            .foregroundStyle(KestaColor.ink)
                        Text("VO2 max")
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Spacing.xSmall) {
                    Text("Target")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(block.targetVO2Max.formatted(.number.precision(.fractionLength(1))))
                        .font(.notation(.largeTitle))
                        .foregroundStyle(KestaColor.coach)
                        .markerUnderline(KestaColor.coach)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Cardio fitness now \(block.startingFitness.vo2Max.formatted(.number.precision(.fractionLength(1)))) VO2 max. Target \(block.targetVO2Max.formatted(.number.precision(.fractionLength(1)))) by the end of the plan."))

            Divider().overlay(KestaColor.hairline)

            Text(block.startingFitness.source.provenance)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.large)
        .background(KestaColor.panel, in: .rect(cornerRadius: 16))
    }
}

extension VO2Source {
    /// Where the number came from, said plainly. The target is always framed as a target.
    var provenance: LocalizedStringResource {
        switch self {
        case .lab: "From your lab test. The target is what this plan aims for."
        case .benchmark(.cooper12Minute): "From your 12-minute run. The target is what this plan aims for."
        case .benchmark(.oneAndHalfMile): "From your 1.5-mile run. The target is what this plan aims for."
        case .benchmark: "From your fitness test. The target is what this plan aims for."
        case .appleHealth: "From Apple Health. The target is what this plan aims for."
        case .heartRateRatio: "Estimated from your heart rates. The target is what this plan aims for."
        case .nonExercise: "Estimated from your answers. A fitness test later makes it more accurate."
        }
    }
}

extension PlanNote {
    var symbol: String {
        switch self {
        case .intensityCappedForHealth: "stethoscope"
        case .startedAtBeginnerForSafety: "shield"
        case .sessionTooShortForIntervals: "clock"
        case .fewerDaysThanRecommended: "calendar"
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
