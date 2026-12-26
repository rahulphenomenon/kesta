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

/// The running app: onboarding until there's a plan, then the tabs. A next block or a changed
/// setup is planned over the current plan (`NextBlockReview`), never by coming back here.
private struct ReadyRoot: View {
    let environment: AppEnvironment
    let systemCheck: SystemCheckModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// With no plan on this iPhone, the account may still hold one. Wait briefly for it, so
    /// onboarding doesn't flash before a restored plan.
    @State private var waitingForAccount: Bool
    /// Bringing back training from an Apple Account, over onboarding.
    @State private var restoring = false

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
                LookingForPlan()
                    .task {
                        // Restoring finishes within a second or two online. Offline, onboarding
                        // follows after a moment; online, it waits up to 10 s for the account,
                        // so a slow network never shows onboarding over a plan the account has.
                        waiting: for tick in 0..<100 {
                            if environment.training.hasPlan { break waiting }
                            // No account to ask: nothing to wait for.
                            if case .failed = environment.account.state { break waiting }
                            if case .failed = environment.store.state { break waiting }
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
                OnboardingFlow(
                    store: environment.training,
                    coach: environment.coach,
                    onRestore: { restoring = true },
                    onMilestone: { environment.reached($0) }
                )
                .transition(.opacity)
                .sheet(isPresented: $restoring) { RestoreAccountView(environment: environment) }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: environment.training.hasPlan)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: waitingForAccount)
        .environment(environment)
        .onChange(of: environment.training.hasPlan, initial: true) { _, hasPlan in
            // A plan can also arrive from the account, with onboarding half done: its answers go.
            if hasPlan { OnboardingDraftStore().delete() }
        }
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

/// The wait at launch. Most of the time it's over before there's anything to read; past a second
/// and a half it says what it's waiting for.
private struct LookingForPlan: View {
    @State private var explains = false

    var body: some View {
        ZStack {
            KestaColor.ground.ignoresSafeArea()
            VStack(spacing: Spacing.large) {
                ProgressView()
                    .tint(KestaColor.inkMuted)
                    .accessibilityLabel(Text("Looking for your plan"))
                Text("Looking for your plan…")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .multilineTextAlignment(.center)
                    .opacity(explains ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.page)
        }
        .animation(.kestaFade, value: explains)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            explains = !Task.isCancelled
        }
    }
}

#Preview("Looking for the plan") {
    LookingForPlan()
}
