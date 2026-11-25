import CoachKit
import SwiftUI
import TrainingKit

/// Builds the first plan, then reveals it. While the coach works, weeks of session shapes draw
/// in, one after another.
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
        .navigationBarBackButtonHidden()
        .task { await model.buildPlan(using: coach) }
    }
}

/// The wait while the plan is built: rows of illustrative sessions drawing in like weeks being
/// written down. These are not the plan's sessions; the reveal shows those.
private struct BuildingPlanView: View {
    private let week = [
        SessionBuilder.easyAerobic(minutes: 30),
        SessionBuilder.norwegian4x4(reps: 4),
        SessionBuilder.shortIntervals(reps: 10, sets: 2),
    ]
    private let rows = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.huge) {
            Spacer()
            TimelineView(.animation(paused: reduceMotion)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: Spacing.small) {
                            ForEach(Array(week.enumerated()), id: \.offset) { index, session in
                                StructureStrip(structure: session)
                                    .mask(alignment: .leading) {
                                        Rectangle().scaleEffect(x: reduceMotion ? 1 : fill(row: row, index: index, time: time), anchor: .leading)
                                    }
                                    .background(alignment: .bottom) {
                                        Rectangle().fill(KestaColor.hairline).frame(height: 1)
                                    }
                            }
                        }
                        .frame(height: 28)
                    }
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.small) {
                HStack(spacing: Spacing.small) {
                    Text("Building your plan")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                    if reduceMotion { ProgressView() }
                }
                Text("Fitting sessions to your goal and your week, then checking each one against Kesta's training rules.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Spacer()
        }
        .screenPadding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.ground)
    }

    /// How much of one shape is drawn: the twelve shapes draw in turn over a cycle, then hold
    /// briefly and start again.
    private func fill(row: Int, index: Int, time: TimeInterval) -> CGFloat {
        let perShape = 0.28
        let slots = Double(rows * week.count)
        let cycle = perShape * slots + 0.8
        let elapsed = time.truncatingRemainder(dividingBy: cycle)
        let start = Double(row * week.count + index) * perShape
        return CGFloat(min(max((elapsed - start) / perShape, 0), 1))
    }
}

#Preview("Building") {
    NavigationStack { BuildingPlanView() }
}
