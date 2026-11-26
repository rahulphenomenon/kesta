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
    /// With no plan on this iPhone, the account may still hold one. Wait briefly for it, so
    /// onboarding doesn't flash before a restored plan.
    @State private var waitingForAccount: Bool

    init(environment: AppEnvironment, systemCheck: SystemCheckModel) {
        self.environment = environment
        self.systemCheck = systemCheck
        _waitingForAccount = State(initialValue: !environment.training.hasPlan)
    }

    var body: some View {
        Group {
            if environment.training.hasPlan {
                MainView(store: environment.training, systemCheck: systemCheck)
                    .transition(.opacity)
            } else if waitingForAccount {
                KestaColor.ground
                    .ignoresSafeArea()
                    .overlay { ProgressView().opacity(0.6) }
                    .task {
                        // Restoring finishes within a second or two online. Offline, onboarding
                        // follows after a moment; online, it waits up to 10 s for the account,
                        // so a slow network never shows onboarding over a plan the account has.
                        waiting: for tick in 0..<100 {
                            if environment.training.hasPlan { break waiting }
                            switch environment.planSync.state {
                            case .synced, .failed, .conflict:
                                break waiting
                            case .idle, .syncing:
                                if tick >= 15, !environment.connectivity.isOnline { break waiting }
                                try? await Task.sleep(for: .milliseconds(100))
                            }
                        }
                        waitingForAccount = false
                    }
            } else {
                OnboardingFlow(store: environment.training, coach: environment.coach)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: environment.training.hasPlan)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: waitingForAccount)
        .environment(environment)
        .task {
            await environment.start()
            await environment.monitorConnectivity()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Inactive (Control Center, a call banner, the app switcher) still counts as
            // foreground; only a backgrounded scene limits the on-device model.
            environment.activity.isForeground = phase != .background
            if phase == .active {
                Task { await environment.resume() }
            }
        }
    }
}
