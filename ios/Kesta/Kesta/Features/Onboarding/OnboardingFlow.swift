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
        .tint(KestaColor.tint)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "Kesta")
                    .font(.title3.weight(.heavy).width(.condensed))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: Spacing.xxLarge)

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    StructureStrip(structure: example, animated: true, showsTrack: false)
                        .frame(height: 140)
                        .accessibilityHidden(true)
                    Text("A typical session: warm up, four hard efforts, cool down.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                }

                Spacer(minLength: Spacing.xxLarge)

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Text("Get measurably fitter.")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(KestaColor.ink)
                    Text("Kesta plans the interval sessions that raise your cardio fitness and fits them to your week.")
                        .font(.title3)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.large)
            .containerRelativeFrame(.vertical, alignment: .top) { height, _ in height }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: Spacing.small) {
                PrimaryActionButton(title: "Get started", action: onStart)
                Text("Takes about 2 minutes. No account needed.")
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
