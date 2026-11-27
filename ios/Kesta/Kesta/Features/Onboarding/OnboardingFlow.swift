import CoachKit
import SwiftUI
import TrainingKit

/// First run: welcome, the questions (Apple Health among them where it's available), the plan
/// being built, then the reveal. Finishing saves the plan, which hands over to the main app;
/// there's no way back into onboarding after.
struct OnboardingFlow: View {
    let store: TrainingStore
    let coach: any Coach
    @Environment(AppEnvironment.self) private var environment
    @State private var model = OnboardingModel()
    @State private var path: [Destination] = []

    enum Destination: Hashable {
        case step(OnboardingStep)
        case reveal
    }

    var body: some View {
        let steps = OnboardingStep.steps(healthAvailable: environment.health.isAvailable)
        NavigationStack(path: $path) {
            WelcomeView { path.append(.step(.goal)) }
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .step(let step):
                        OnboardingStepView(step: step, steps: steps, model: model) { advance(from: step) }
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
        if let next = step.next(healthAvailable: environment.health.isAvailable) {
            path.append(.step(next))
        } else if model.makeProfile() != nil {
            path.append(.reveal)
        }
    }
}

// MARK: - Welcome

/// The first screen: the shape of a session as the hero, one promise, one action.
struct WelcomeView: View {
    let onStart: () -> Void

    /// An illustrative session for the hero: the shape of a 4 × 4.
    private let example = SessionBuilder.norwegian4x4(reps: 4)
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        // The content fills the screen, shape above and words low, near the action; at large
        // text sizes it scrolls instead.
        GeometryReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "kesta")
                    .font(.numeral(.title3, weight: .medium))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: Spacing.xxLarge)

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    StructureStrip(structure: example)
                        .frame(height: 140)
                        // Draws in once, left to right, the way a session unfolds.
                        .mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: drawn || reduceMotion ? 1 : 0, anchor: .leading)
                        }
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: "4 × 4′")
                            .font(.numeral(.subheadline, weight: .medium))
                            .foregroundStyle(KestaColor.ink)
                        Spacer(minLength: Spacing.small)
                        Text("\(example.totalSeconds / 60) min")
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                    .opacity(drawn || reduceMotion ? 1 : 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("An example session: four hard four-minute intervals with easy recoveries between, \(example.totalSeconds / 60) minutes in all."))

                Spacer(minLength: Spacing.huge)
                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Text("Get measurably fitter.")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Kesta plans interval sessions like this one, fits them to your week, and coaches you through every rep.")
                        .font(.body)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(drawn || reduceMotion ? 1 : 0)
                .offset(y: drawn || reduceMotion ? 0 : Spacing.large)
                .animation(reduceMotion ? nil : .kesta.delay(0.9), value: drawn)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, Spacing.large)
            .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: Spacing.small) {
                PrimaryActionButton(title: "Get started", action: onStart)
                Text("About two minutes.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .padding(.bottom, Spacing.xSmall)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear {
            guard !drawn, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).delay(0.2)) { drawn = true }
        }
    }
}

#Preview("Welcome") {
    NavigationStack { WelcomeView {} }
}

#Preview("Welcome, AX3") {
    NavigationStack { WelcomeView {} }
        .environment(\.dynamicTypeSize, .accessibility3)
}
