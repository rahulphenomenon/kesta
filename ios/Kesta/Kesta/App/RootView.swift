import SwiftUI

struct RootView: View {
    let launch: AppLaunch

    var body: some View {
        switch launch {
        case .ready(let environment, let systemCheck):
            ReadyRoot(environment: environment, systemCheck: systemCheck)
        case .setupRequired(let issue):
            SetupRequiredView(issue: issue)
        }
    }
}

/// The running app: onboarding until there's a plan, then Today and Plan. Finishing onboarding
/// is a one-way door; "Start over" in Settings is the only way back.
private struct ReadyRoot: View {
    let environment: AppEnvironment
    let systemCheck: SystemCheckModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if environment.training.hasPlan {
                MainView(store: environment.training, systemCheck: systemCheck)
                    .transition(.opacity)
            } else {
                OnboardingFlow(store: environment.training, coach: environment.coach)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: environment.training.hasPlan)
        .environment(environment)
        .task {
            await environment.start()
            await environment.monitorConnectivity()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Inactive (Control Center, a call banner, the app switcher) still counts as
            // foreground; only a backgrounded scene limits the on-device model.
            environment.activity.isForeground = phase != .background
        }
    }
}
