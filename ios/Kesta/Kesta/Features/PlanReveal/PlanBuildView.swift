import CoachKit
import SwiftUI
import TrainingKit

/// Builds the first plan, then reveals it. While the coach works, the board shows a session
/// being drawn.
struct PlanBuildView: View {
    let model: OnboardingModel
    let coach: any Coach
    let onStart: (PlanResult) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let result = model.result, let authorship = model.authorship {
                PlanRevealView(result: result, authorship: authorship) { onStart(result) }
                    .transition(.opacity)
            } else {
                BuildingPlanView()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: model.result != nil)
        .task { await model.buildPlan(using: coach) }
    }
}

/// The wait while the plan is built: a session drawn on the board, over and over.
private struct BuildingPlanView: View {
    private let example = SessionBuilder.norwegian4x4(reps: 4)
    @State private var drawing = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Spacer()
            StructureStrip(structure: example, animated: true, showsTrack: false)
                .frame(height: 96)
                .id(drawing)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                HStack(spacing: Spacing.small) {
                    Text("Building your plan")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(KestaColor.ink)
                    if reduceMotion { ProgressView() }
                }
                Text("Fitting it to your goal and your week.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.ground)
        .accessibilityElement(children: .combine)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.8))
                drawing += 1
            }
        }
    }
}
