import SwiftUI

/// The app after onboarding: Today and Plan as peer tabs.
struct MainView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel

    var body: some View {
        TabView {
            Tab("Today", systemImage: "sun.max") {
                TodayView(store: store, systemCheck: systemCheck)
            }
            Tab("Plan", systemImage: "calendar") {
                PlanView(store: store)
            }
        }
        .tint(KestaColor.tint)
    }
}
