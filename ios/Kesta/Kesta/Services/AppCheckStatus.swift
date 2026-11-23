import FirebaseAppCheck
import Foundation
import Observation
import os

/// Confirms this install can get App Check tokens: a standard token (Firestore) and a limited-use
/// token (AI Logic, with replay protection). Both services enforce App Check.
@MainActor
@Observable
final class AppCheckStatus {
    enum State: Equatable {
        case unknown
        case checking
        case verified(expires: Date)
        case failed
    }

    private(set) var state: State = .unknown
    private let logger = Logger(subsystem: "app.kesta", category: "AppCheck")

    func verify() async {
        state = .checking
        do {
            let appCheck = AppCheck.appCheck()
            let token = try await appCheck.token(forcingRefresh: false)
            _ = try await appCheck.limitedUseToken()
            state = .verified(expires: token.expirationDate)
        } catch {
            state = .failed
            // In DEBUG, the SDK logs the debug token to register when this fails.
            logger.error("App Check token unavailable: \(String(describing: type(of: error)), privacy: .public)")
        }
    }
}
