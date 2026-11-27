import SwiftUI

/// The app after onboarding: Today, Progress and Plan as peer tabs, and a session full screen over both.
struct MainView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var launcher = SessionLauncher()
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TabView {
            Tab("Today", systemImage: "sun.max") {
                TodayView(store: store, systemCheck: systemCheck)
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis") {
                AnalyticsView(store: store)
            }
            Tab("Plan", systemImage: "calendar") {
                PlanView(store: store)
            }
        }
        .tint(KestaColor.ink)
        .environment(launcher)
        .fullScreenCover(item: $launcher.running) { launch in
            if let profile = store.snapshot?.profile {
                SessionFlowView(launch: launch, profile: profile, store: store, coach: environment.coach, health: environment.health, voice: environment.cueVoice(), preferences: environment.preferences, developer: environment.developerSettings)
            }
        }
    }
}
