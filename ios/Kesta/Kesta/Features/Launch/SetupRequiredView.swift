import SwiftUI

/// Shown instead of crashing when the build has no valid Firebase config. Only developers can
/// reach it: release builds always bundle the config.
struct SetupRequiredView: View {
    let issue: FirebaseBootstrap.Issue

    var body: some View {
        ContentUnavailableView {
            Label("Firebase isn't set up", systemImage: "wrench.and.screwdriver")
        } description: {
            Text(detail)
        }
    }

    private var detail: LocalizedStringResource {
        switch issue {
        case .missingConfigFile:
            "This build has no GoogleService-Info.plist. Add the file for app.kesta.ios to ios/Kesta/Kesta/Resources, then build again."
        case .invalidConfigFile:
            "GoogleService-Info.plist can't be read. Download it again from the Firebase console, then build again."
        case .bundleIdentifierMismatch(let expected, let found):
            "GoogleService-Info.plist is for \(found), but this app is \(expected). Download the file for \(expected)."
        }
    }
}

#Preview("Missing config") {
    SetupRequiredView(issue: .missingConfigFile)
}

#Preview("Unreadable config, dark") {
    SetupRequiredView(issue: .invalidConfigFile)
        .preferredColorScheme(.dark)
}

#Preview("Wrong app, AX5") {
    SetupRequiredView(issue: .bundleIdentifierMismatch(expected: "app.kesta.ios", found: "com.example.other"))
        .environment(\.dynamicTypeSize, .accessibility5)
}
