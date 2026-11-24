import CoachKit
import SwiftUI
import TrainingKit

/// First run: welcome, seven questions, the plan being built, then the reveal. Finishing saves
/// the plan, which hands over to the main app; there's no way back into onboarding after.
struct OnboardingFlow: View {
    let store: TrainingStore
    let coach: any Coach
    @State private var model = OnboardingModel()
    @State private var path: [Destination] = []

    enum Destination: Hashable {
        case step(OnboardingStep)
        case reveal
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView { path.append(.step(.goal)) }
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .step(let step):
                        OnboardingStepView(step: step, model: model) { advance(from: step) }
                    case .reveal:
                        PlanBuildView(model: model, coach: coach) { result in
                            if let profile = model.profile {
                                store.save(profile: profile, result: result, authorship: model.authorship)
                            }
                        }
                    }
                }
        }
        .tint(KestaColor.ink)
    }

    private func advance(from step: OnboardingStep) {
        if let next = step.next {
            path.append(.step(next))
        } else {
            if model.makeProfile() != nil { path.append(.reveal) }
        }
    }
}

// MARK: - Welcome

/// The first screen: what Kesta does for you, in one look.
struct WelcomeView: View {
    let onStart: () -> Void

    /// An illustrative session for the hero: the shape of a 4 × 4.
    private let example = SessionBuilder.norwegian4x4(reps: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "kesta")
                .font(.numeral(.title3, weight: .medium))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: Spacing.xxLarge)

            StructureStrip(structure: example)
                .frame(height: 120)
                .accessibilityHidden(true)

            Spacer(minLength: Spacing.xxLarge)

            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("Get measurably fitter.")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                Text("Kesta plans the interval sessions that raise your cardio fitness, fits them to your week, and coaches you through each one.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.vertical, Spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: Spacing.small) {
                PrimaryActionButton(title: "Get started", action: onStart)
                Text("About two minutes. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .padding(.bottom, Spacing.xSmall)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

#Preview("Welcome") {
    NavigationStack { WelcomeView {} }
}

#Preview("Welcome, dark, AX3") {
    NavigationStack { WelcomeView {} }
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility3)
}
