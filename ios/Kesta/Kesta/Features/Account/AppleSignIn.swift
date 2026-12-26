import AuthenticationServices
import ProductKit
import SwiftUI

/// Apple's own button, set up the way Kesta uses it: no name, no email, only a stable ID.
struct AppleSignInButton: View {
    var label: SignInWithAppleButton.Label = .continue
    /// Hands over what Apple returned, or `nil` when it failed. Cancelling does nothing.
    let onResult: (AppleAuthorization?) -> Void
    @State private var nonce = AppleNonce()

    var body: some View {
        SignInWithAppleButton(label) { request in
            nonce = AppleNonce()
            request.requestedScopes = []
            request.nonce = nonce.hashed
        } onCompletion: { result in
            switch result {
            case .success(let authorization):
                onResult(AppleAuthorization(authorization.credential, nonce: nonce))
            case .failure(let error):
                if (error as? ASAuthorizationError)?.code != .canceled { onResult(nil) }
            }
        }
        .signInWithAppleButtonStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
        .clipShape(.capsule)
    }
}

extension AppleAuthorization {
    init?(_ credential: any ASAuthorizationCredential, nonce: AppleNonce) {
        guard let apple = credential as? ASAuthorizationAppleIDCredential,
              let token = apple.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        self.init(idToken: token, rawNonce: nonce.raw, authorizationCode: apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
    }
}

/// Linking an account with Apple, wherever it's offered: what's happening, what went wrong, and
/// the question when that Apple Account already trains with Kesta.
@MainActor
@Observable
final class AppleLinkModel {
    enum State: Equatable {
        case idle
        case working
        /// The Apple Account already has a Kesta account; joining it is the athlete's call.
        case askingToJoin
        case done
        case failed(LocalizedStringResource)
    }

    private(set) var state: State = .idle
    let environment: AppEnvironment
    let place: AnalyticsPlace

    init(environment: AppEnvironment, place: AnalyticsPlace) {
        self.environment = environment
        self.place = place
    }

    var isWorking: Bool { state == .working }

    func connect(_ authorization: AppleAuthorization?) {
        guard state != .working else { return }
        guard let authorization else { return fail("Apple couldn't sign you in. Try again.") }
        state = .working
        Task {
            do {
                switch try await environment.connectApple(idToken: authorization.idToken, rawNonce: authorization.rawNonce) {
                case .linked:
                    state = .done
                    environment.analytics.track(.accountLinked(place: place, joinedExisting: false))
                case .existingAccount:
                    state = .askingToJoin
                }
            } catch {
                explain(error)
            }
        }
    }

    func join() {
        state = .working
        Task {
            do {
                try await environment.joinExistingAccount()
                state = .done
                environment.analytics.track(.accountLinked(place: place, joinedExisting: true))
            } catch {
                explain(error)
            }
        }
    }

    /// The question has closed. What it found is kept, because closing can come before the
    /// answer that closed it.
    func questionClosed() {
        if state == .askingToJoin { state = .idle }
    }

    func declineToJoin() {
        environment.cancelJoin()
        state = .idle
    }

    private func explain(_ error: AccountLinkError) {
        switch error {
        case .cancelled: state = .idle
        case .offline: fail("You're offline. Try again when you're back online.")
        case .unavailable: fail("Signing in with Apple isn't available right now. Your training is still on this iPhone.")
        case .failed: fail("That didn't work, and nothing changed. Try again.")
        }
    }

    private func fail(_ message: LocalizedStringResource) {
        state = .failed(message)
        environment.analytics.track(.accountLinkFailed(place: place))
    }
}

extension View {
    /// Asks before joining an account that already exists.
    func joinQuestion(_ model: AppleLinkModel) -> some View {
        confirmationDialog(
            "This Apple Account already trains with Kesta",
            isPresented: Binding { model.state == .askingToJoin } set: { if !$0 { model.questionClosed() } },
            titleVisibility: .visible
        ) {
            Button("Bring this iPhone into it") { model.join() }
            Button("Not now", role: .cancel) { model.declineToJoin() }
        } message: {
            Text("Your sessions and fitness from both are kept together. If the plans differ, you choose which one to follow.")
        }
    }
}
