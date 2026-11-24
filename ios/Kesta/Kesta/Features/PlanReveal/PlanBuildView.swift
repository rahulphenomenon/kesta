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

/// The wait while the plan is built: a session's profile filling in from left to right.
private struct BuildingPlanView: View {
    private let example = SessionBuilder.norwegian4x4(reps: 4)
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            Spacer()
            ZStack {
                StructureStrip(structure: example)
                    .opacity(0.15)
                StructureStrip(structure: example)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: reduceMotion ? 1 : progress, anchor: .leading)
                    }
            }
            .frame(height: 96)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                HStack(spacing: Spacing.small) {
                    Text("Building your plan")
                        .font(.title2.weight(.semibold))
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
        .padding(.horizontal, Spacing.page)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.ground)
        .accessibilityElement(children: .combine)
        .navigationBarBackButtonHidden()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false)) { progress = 1 }
        }
    }
}
