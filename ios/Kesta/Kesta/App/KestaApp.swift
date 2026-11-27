import SwiftUI

@main
struct KestaApp: App {
    @State private var launch: AppLaunch

    init() {
        switch FirebaseBootstrap.configure() {
        case .success:
            let environment = AppEnvironment()
            _launch = State(initialValue: .ready(environment, systemCheck: SystemCheckModel(environment: environment)))
        case .failure(let issue):
            _launch = State(initialValue: .setupRequired(issue))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(launch: launch)
                // Kesta is dark only (DESIGN.md).
                .preferredColorScheme(.dark)
        }
    }
}

/// The outcome of launch: a working app, or a designed setup state when Firebase can't start.
enum AppLaunch {
    case ready(AppEnvironment, systemCheck: SystemCheckModel)
    case setupRequired(FirebaseBootstrap.Issue)
}
