import FirebaseAuth
import Foundation
import Observation
import os

/// The signed-in account. Kesta signs in anonymously at first launch, so the first workout needs
/// no account. "Keep your progress" (Sign in with Apple) links to this account later.
@MainActor
@Observable
final class AccountService {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(uid: String, isAnonymous: Bool)
        case failed(AccountError)
    }

    enum AccountError: Error, Equatable {
        case offline
        case rateLimited
        /// Anonymous sign-in is turned off for the Firebase project.
        case providerDisabled
        case unexpected(code: Int)
    }

    private(set) var state: State = .signedOut
    private let auth: Auth
    private let logger = Logger(subsystem: "app.kesta", category: "Account")

    init(auth: Auth = Auth.auth()) {
        self.auth = auth
    }

    var uid: String? {
        if case .signedIn(let uid, _) = state { uid } else { nil }
    }

    /// Restores the persisted session, or signs in anonymously. Returns the user ID on success.
    @discardableResult
    func signInIfNeeded() async -> String? {
        if let user = auth.currentUser {
            state = .signedIn(uid: user.uid, isAnonymous: user.isAnonymous)
            return user.uid
        }
        state = .signingIn
        do {
            let result = try await auth.signInAnonymously()
            state = .signedIn(uid: result.user.uid, isAnonymous: result.user.isAnonymous)
            logger.info("Signed in anonymously")
            return result.user.uid
        } catch {
            let accountError = Self.map(error)
            state = .failed(accountError)
            logger.error("Anonymous sign-in failed: \(String(describing: accountError), privacy: .public)")
            return nil
        }
    }

    private static func map(_ error: any Error) -> AccountError {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain, let code = AuthErrorCode(rawValue: nsError.code) else {
            return .unexpected(code: nsError.code)
        }
        switch code {
        case .networkError: return .offline
        case .tooManyRequests: return .rateLimited
        case .operationNotAllowed, .adminRestrictedOperation: return .providerDisabled
        default: return .unexpected(code: nsError.code)
        }
    }
}
