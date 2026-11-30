import SwiftUI

/// The app's tabs, so any screen can switch to another.
enum MainTab: Hashable {
    case today
    case coach
    case progress
    case plan
}

/// The app after onboarding: Today, Coach, Progress and Plan as peer tabs, and a session full
/// screen over them.
struct MainView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var launcher = SessionLauncher()
    @State private var selection: MainTab = .today
    /// The conversation lives as long as the app, so switching tabs never loses it.
    @State private var coach: CoachModel?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: .today) {
                TodayView(store: store, systemCheck: systemCheck)
            }
            Tab("Coach", systemImage: "bubble.left.and.text.bubble.right", value: .coach) {
                if let coach {
                    CoachView(model: coach)
                }
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: .progress) {
                AnalyticsView(store: store)
            }
            Tab("Plan", systemImage: "calendar", value: .plan) {
                PlanView(store: store)
            }
        }
        .environment(\.talkToCoach, TalkToCoachAction { selection = .coach })
        .onAppear {
            if coach == nil { coach = CoachModel(coach: environment.coach, store: store) }
            if environment.continuesInCoach {
                environment.continuesInCoach = false
                coach?.continueFromOnboarding()
                selection = .coach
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
