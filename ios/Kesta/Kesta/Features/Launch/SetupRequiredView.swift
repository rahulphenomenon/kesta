import SwiftUI

/// Shown instead of crashing when the build has no valid Firebase config. Debug builds say what to
/// fix; a release build should never get here, and if one does it says what a person can do.
struct SetupRequiredView: View {
    let issue: FirebaseBootstrap.Issue

    var body: some View {
        ContentUnavailableView {
            #if DEBUG
            Label("Firebase isn't set up", systemImage: "wrench.and.screwdriver")
            #else
            Label("Kesta can't start", systemImage: "exclamationmark.circle")
            #endif
        } description: {
            #if DEBUG
            Text(detail)
            #else
            Text("Something is missing from this version of the app. Update Kesta from the App Store, or delete it and install it again.")
            #endif
        }
        .background(KestaColor.ground)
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
