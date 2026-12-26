import FirebaseAppCheck
import FirebaseCore
import FirebaseFirestore
import Foundation
import os

/// Configures Firebase exactly once, before any Firebase API is touched.
///
/// A missing or invalid `GoogleService-Info.plist` is a developer setup problem, not a crash: the
/// app shows a designed "setup required" state instead (ios/AGENTS.md, Firebase setup).
enum FirebaseBootstrap {
    enum Issue: Error, Equatable {
        case missingConfigFile
        case invalidConfigFile
        case bundleIdentifierMismatch(expected: String, found: String)
    }

    private static let logger = Logger(subsystem: "app.kesta", category: "Firebase")

    static func configure(bundle: Bundle = .main) -> Result<Void, Issue> {
        guard let path = bundle.path(forResource: "GoogleService-Info", ofType: "plist") else {
            logger.error("GoogleService-Info.plist is missing from the app bundle")
            return .failure(.missingConfigFile)
        }
        guard let options = FirebaseOptions(contentsOfFile: path) else {
            logger.error("GoogleService-Info.plist could not be read")
            return .failure(.invalidConfigFile)
        }
        if let bundleID = bundle.bundleIdentifier, options.bundleID != bundleID {
            let configured = options.bundleID
            logger.error("GoogleService-Info.plist belongs to a different app")
            return .failure(.bundleIdentifierMismatch(expected: bundleID, found: configured))
        }

        // App Check must be set up before FirebaseApp.configure().
        AppCheck.setAppCheckProviderFactory(KestaAppCheckProviderFactory())
        FirebaseApp.configure(options: options)
        clearCacheIfNeeded()
        return .success(())
    }

    /// The Firebase project in use, once configured.
    static var projectID: String? { FirebaseApp.app()?.options.projectID }

    private static let clearsCacheKey = "firestore.clearsCacheAtLaunch"

    /// Empties Firestore's cache on this iPhone at the next launch, once the athlete has deleted
    /// their data. Firestore can only do it before anything has used it.
    static func clearCacheAtNextLaunch() {
        UserDefaults.standard.set(true, forKey: clearsCacheKey)
    }

    private static func clearCacheIfNeeded() {
        guard UserDefaults.standard.bool(forKey: clearsCacheKey) else { return }
        // Firestore does this on its own queue before any later call, so nothing waits for it.
        // Whatever the new account hadn't sent yet goes up again: this iPhone keeps its own copy.
        // A completion handler, because an `await` would let the app reach Firestore first.
        Firestore.firestore().clearPersistence { error in
            if let error {
                logger.error("Couldn't clear the cache: \((error as NSError).code, privacy: .public)")
            } else {
                UserDefaults.standard.removeObject(forKey: clearsCacheKey)
            }
        }
    }
}

/// Debug builds use App Check debug tokens (registered in the Firebase console, never committed).
/// Release builds use App Attest. Nonisolated: Firebase may call it from any thread.
nonisolated private final class KestaAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        #if DEBUG
        AppCheckDebugProvider(app: app)
        #else
        AppAttestProvider(app: app)
        #endif
    }
}
