// Firebase documents `Auth` and `User` as thread-safe, but doesn't mark `User` Sendable yet.
@preconcurrency import FirebaseAuth
import Foundation
import Observation
import os

/// How linking an account with Apple went.
enum AccountLinkOutcome: Equatable {
    /// The same account, now also reachable from a new iPhone.
    case linked
    /// This Apple Account already has a Kesta account. Nothing has changed;
    /// `AppEnvironment.joinExistingAccount()` moves this iPhone into it.
    case existingAccount
}

enum AccountLinkError: Error, Equatable {
    case offline
    case cancelled
    /// Sign in with Apple is turned off for the Firebase project, or there's no account to link.
    case unavailable
    case failed
}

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

        /// Firebase's own number where there is one, for reports.
        var code: Int {
            switch self {
            case .offline: 17020
            case .rateLimited: 17010
            case .providerDisabled: 17006
            case .unexpected(let code): code
            }
        }
    }

    /// Why the account couldn't be deleted.
    enum LeaveError: Error, Equatable {
        case offline
        /// The sign-in with Apple was for another Apple Account, or didn't count as recent.
        case needsAppleSignIn
        case failed
    }

    private(set) var state: State = .signedOut
    /// Whether the account can be reached from another iPhone with Sign in with Apple.
    private(set) var isLinkedToApple = false
    /// The account is being replaced (deleted, or joined with another). Nothing else may start
    /// syncing until it's settled.
    @ObservationIgnored private(set) var isChanging = false
    /// Called when the account is gone without this iPhone asking: deleted from another device, or
    /// turned off. Set by the app environment.
    @ObservationIgnored var onLost: (() -> Void)?

    private let auth: Auth
    /// Signs in to the account an Apple Account already has, once the athlete agrees. Apple's
    /// token works once, so Firebase hands back this credential in its place.
    @ObservationIgnored private var joinCredential: AuthCredential?
    @ObservationIgnored private var watching: Task<Void, Never>?
    private let logger = Logger(subsystem: "app.kesta", category: "Account")

    init(auth: Auth = Auth.auth()) {
        self.auth = auth
        let changes = auth.authStateChanges.map { $0?.uid }
        watching = Task { [weak self] in
            for await uid in changes where uid == nil { self?.signedOutElsewhere() }
        }
    }

    var uid: String? {
        if case .signedIn(let uid, _) = state { uid } else { nil }
    }

    /// Whether Firebase remembers an account on this iPhone, signed in this launch or not.
    var hasAccount: Bool { auth.currentUser != nil }

    /// Restores the persisted session, or signs in anonymously. Returns the user ID on success.
    @discardableResult
    func signInIfNeeded() async -> String? {
        if let user = auth.currentUser {
            signedIn(user)
            return user.uid
        }
        state = .signingIn
        do {
            let result = try await auth.signInAnonymously()
            signedIn(result.user)
            logger.info("Signed in anonymously")
            return result.user.uid
        } catch {
            let accountError = Self.map(error)
            state = .failed(accountError)
            logger.error("Anonymous sign-in failed: \(String(describing: accountError), privacy: .public)")
            return nil
        }
    }

    private func signedIn(_ user: User) {
        state = .signedIn(uid: user.uid, isAnonymous: user.isAnonymous)
        isLinkedToApple = user.providerData.contains { $0.providerID == AuthProviderID.apple.rawValue }
    }

    private func signedOut() {
        state = .signedOut
        isLinkedToApple = false
        joinCredential = nil
    }

    /// Firebase signs out by itself when the server says the account no longer exists.
    private func signedOutElsewhere() {
        guard !isChanging, case .signedIn = state, auth.currentUser == nil else { return }
        signedOut()
        logger.notice("The account is gone")
        onLost?()
    }

    // MARK: - Changing accounts

    /// Runs `change` with the account held still: syncing doesn't restart on its own meanwhile.
    func changing<Value, Failure: Error>(_ change: () async throws(Failure) -> Value) async throws(Failure) -> Value {
        isChanging = true
        defer { isChanging = false }
        return try await change()
    }

    // MARK: - Sign in with Apple

    /// Links the signed-in account with Apple. The account and everything in it stay as they are.
    func linkApple(idToken: String, rawNonce: String) async throws(AccountLinkError) -> AccountLinkOutcome {
        guard let user = auth.currentUser else { throw .unavailable }
        if isLinkedToApple { return .linked }
        let credential = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: nil)
        do {
            let result = try await user.link(with: credential)
            signedIn(result.user)
            logger.info("Linked the account with Apple")
            return .linked
        } catch {
            let nsError = error as NSError
            switch AuthErrorCode(rawValue: nsError.code) {
            case .credentialAlreadyInUse?, .emailAlreadyInUse?, .accountExistsWithDifferentCredential?:
                guard nsError.domain == AuthErrorDomain,
                      let updated = nsError.userInfo[AuthErrors.userInfoUpdatedCredentialKey] as? AuthCredential
                else { break }
                joinCredential = updated
                logger.info("The Apple Account already has a Kesta account")
                return .existingAccount
            case .providerAlreadyLinked?:
                signedIn(user)
                return .linked
            default: break
            }
            throw linkError(error, "Linking with Apple failed")
        }
    }

    /// Signs in to the account `linkApple` found, leaving this one. Returns its user ID. On
    /// failure this iPhone stays in the account it was in.
    func join() async throws(AccountLinkError) -> String {
        guard let joinCredential else { throw .failed }
        do {
            let result = try await auth.signIn(with: joinCredential)
            self.joinCredential = nil
            signedIn(result.user)
            logger.info("Joined the Apple Account's Kesta account")
            return result.user.uid
        } catch {
            throw linkError(error, "Joining the account failed")
        }
    }

    func forgetJoin() { joinCredential = nil }

    private func linkError(_ error: any Error, _ message: StaticString) -> AccountLinkError {
        let mapped = Self.map(error)
        logger.error("\(message): \(String(describing: mapped), privacy: .public)")
        return switch mapped {
        case .offline: .offline
        case .providerDisabled: .unavailable
        case .rateLimited, .unexpected: .failed
        }
    }

    // MARK: - Leaving

    /// The account this iPhone is in now, to delete once it has joined another. `nil` when it can
    /// be reached some other way (Apple, or anything added later), so it isn't left behind.
    func accountToLeave() -> LeftAccount? {
        guard let user = auth.currentUser, user.providerData.isEmpty else { return nil }
        return LeftAccount(user: user)
    }

    /// Proves the athlete is here with a new sign-in with Apple, which Firebase asks for before a
    /// linked account can be deleted.
    func reauthenticate(_ apple: AppleAuthorization) async throws(LeaveError) {
        guard let user = auth.currentUser else { throw .needsAppleSignIn }
        let credential = OAuthProvider.appleCredential(withIDToken: apple.idToken, rawNonce: apple.rawNonce, fullName: nil)
        do {
            _ = try await user.reauthenticate(with: credential)
        } catch {
            logger.error("Signing in with Apple again failed: \(String(describing: Self.map(error)), privacy: .public)")
            throw Self.leaveError(error)
        }
    }

    /// Removes Kesta from the Apple Account's list of apps. Never stops a deletion: the athlete
    /// can also do it in Settings → Apple Account → Sign in with Apple.
    func revokeApple(_ apple: AppleAuthorization) async {
        // Without a user, Firebase never answers.
        guard let code = apple.authorizationCode, auth.currentUser != nil else {
            logger.error("Couldn't revoke Sign in with Apple: no authorization code")
            return
        }
        do {
            try await auth.revokeToken(withAuthorizationCode: code)
        } catch {
            logger.error("Couldn't revoke Sign in with Apple: \(String(describing: Self.map(error)), privacy: .public)")
        }
    }

    /// Deletes the signed-in account. Its data must be gone first (`AccountDeletion`), and one
    /// linked to Apple must have signed in again (`reauthenticate`).
    ///
    /// Firebase may ask for a recent sign-in, which an account without Apple can't give. That one
    /// is signed out instead: it holds nothing, and nothing can reach it again.
    func deleteAccount() async throws(LeaveError) {
        guard let user = auth.currentUser else { return signedOut() }
        do {
            try await user.delete()
            logger.info("Deleted the account")
        } catch {
            let mapped = Self.map(error)
            switch AuthErrorCode(rawValue: (error as NSError).code) {
            // Gone already.
            case .userNotFound?, .userTokenExpired?, .invalidUserToken?: break
            case .requiresRecentLogin? where user.providerData.isEmpty: break
            default:
                logger.error("Deleting the account failed: \(String(describing: mapped), privacy: .public)")
                throw Self.leaveError(error)
            }
            logger.notice("The account can't be deleted, signing out: \(String(describing: mapped), privacy: .public)")
            do {
                try auth.signOut()
            } catch {
                throw .failed
            }
        }
        signedOut()
    }

    private static func leaveError(_ error: any Error) -> LeaveError {
        if map(error) == .offline { return .offline }
        return switch AuthErrorCode(rawValue: (error as NSError).code) {
        case .requiresRecentLogin?, .userMismatch?: .needsAppleSignIn
        default: .failed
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

/// An account this iPhone has left for another, still holding a sign-in good enough to empty it.
struct LeftAccount {
    fileprivate let user: User

    var uid: String { user.uid }

    /// Makes this account the signed-in one of `auth`, a second connection to Firebase.
    func signIn(to auth: Auth) async throws {
        try await auth.updateCurrentUser(user)
    }
}
