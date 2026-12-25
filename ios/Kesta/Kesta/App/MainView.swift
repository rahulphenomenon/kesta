import ProductKit
import SwiftUI
import TrainingKit

/// The app's tabs, so any screen can switch to another.
enum MainTab: Hashable {
    case today
    case coach
    case progress
    case plan
}

/// The app after onboarding: Train, Coach, Progress and Plan as peer tabs, and a session full
/// screen over them.
struct MainView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var launcher = SessionLauncher()
    @State private var selection: MainTab = .today
    /// The session to start once Kesta Pro has closed.
    @State private var startsAfterPaywall: PlannedSession?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TabView(selection: $selection) {
            Tab("Train", systemImage: "house", value: .today) {
                TodayView(store: store, systemCheck: systemCheck)
            }
            Tab("Coach", systemImage: "bubble.left.and.text.bubble.right", value: .coach) {
                CoachView(model: environment.conversation)
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: .progress) {
                AnalyticsView(store: store)
            }
            Tab("Plan", systemImage: "calendar", value: .plan) {
                PlanView(store: store)
            }
        }
        .environment(\.talkToCoach, TalkToCoachAction { selection = .coach })
        .onAppear(perform: open)
        .onChange(of: environment.conversation.proRequests) { old, new in
            // A new conversation counts from zero again.
            if new > old { launcher.paywall = PaywallRequest(trigger: .coach) }
        }
        .onChange(of: selection) { _, tab in environment.analytics.track(.tabOpened(tab.measured)) }
        .tint(KestaColor.ink)
        .environment(launcher)
        .fullScreenCover(item: $launcher.running) { launch in
            if let profile = store.snapshot?.profile {
                SessionFlowView(launch: launch, profile: profile, store: store, coach: environment.coach, health: environment.health, voice: environment.cueVoice, preferences: environment.preferences, developer: environment.developerSettings)
            }
        }
        .sheet(item: $launcher.paywall, onDismiss: startAfterPaywall) { request in
            environment.paywall(for: request) { startsAfterPaywall = request.session }
        }
        .confirmationDialog("Your last session isn't saved yet", isPresented: isBlocked, titleVisibility: .visible, presenting: launcher.blocked) { session in
            Button("Save what you did") {
                if let journal = environment.interruptedSession { launcher.save(journal) }
            }
            Button("Discard it and start", role: .destructive) {
                environment.discardInterruptedSession()
                launcher.start(session)
            }
            Button("Not now", role: .cancel) {}
        } message: { _ in
            Text("Starting another one would lose it.")
        }
    }

    private func open() {
        launcher.allowsSession = { environment.access.allows(.session) }
        launcher.hasUnsavedSession = { environment.interruptedSession != nil }
        if environment.continuesInCoach {
            environment.continuesInCoach = false
            environment.conversation.continueFromOnboarding()
            selection = .coach
        } else if environment.introducesPro {
            introducePro()
        }
    }

    /// Kesta Pro, once, over a brand-new plan. Easy to put away: the first sessions are free.
    private func introducePro() {
        environment.introducesPro = false
        guard environment.remoteConfig.values.paywallAfterOnboarding, environment.access.isOffered else { return }
        Task {
            // The plan shows first, so it's clear what this is about.
            try? await Task.sleep(for: .seconds(1.2))
            if launcher.running == nil { launcher.paywall = PaywallRequest(trigger: .onboarding) }
        }
    }

    private var isBlocked: Binding<Bool> {
        Binding { launcher.blocked != nil } set: { if !$0 { launcher.blocked = nil } }
    }

    private func startAfterPaywall() {
        guard let session = startsAfterPaywall else { return }
        startsAfterPaywall = nil
        launcher.start(session)
    }
}

private extension MainTab {
    var measured: AnalyticsEvent.Tab {
        switch self {
        case .today: .train
        case .coach: .coach
        case .progress: .progress
        case .plan: .plan
        }
    }
}

extension AppEnvironment {
    /// Kesta Pro, over whatever asked for it.
    func paywall(for request: PaywallRequest, onPurchased: @escaping () -> Void = {}) -> PaywallView {
        PaywallView(
            trigger: request.trigger,
            purchases: purchases,
            reminders: reminders,
            structure: (request.session ?? nextSession)?.structure,
            freeSessionsLeft: access.freeSessionsLeft,
            terms: remoteConfig.values.terms,
            track: analytics.track,
            onPurchased: onPurchased
        )
    }

    private var nextSession: PlannedSession? {
        let today = Calendar.current.startOfDay(for: .now)
        return training.snapshot?.block.sessions.first { $0.status == .planned && $0.date >= today }
    }
}
