import Foundation
import os
import ProductKit
import TrainingKit

// The account as a whole: linking it with Apple, joining one the athlete already has, and
// deleting everything. Each spans every service that knows the account, so the order matters:
// what stops, what's saved, what's sent, and only then what goes.

private let logger = Logger(subsystem: "app.kesta", category: "Account")

extension AppEnvironment {
    // MARK: - Starting

    /// Signs in if needed, then starts everything that follows the account.
    private func beginAccount() async {
        guard let uid = await account.signInIfNeeded() else { return }
        async let identified: Void = identityChanged(to: uid)
        await startSync(uid: uid)
        await identified
    }

    private func startSync(uid: String) async {
        await store.ensureAccountDocument(uid: uid)
        guard case .ready = store.state else { return }
        await planSync.start(uid: uid)
        lens.start(uid: uid)
    }

    private func stopSync() {
        planSync.signOut()
        lens.signOut()
        store.signOut()
    }

    /// The account went without this iPhone asking: deleted from another device, or turned off.
    /// The training here stays, in a new account.
    func replaceLostAccount() async {
        guard !account.isChanging, account.uid == nil else { return }
        stopSync()
        await beginAccount()
    }

    // MARK: - Sign in with Apple

    /// Links this iPhone's account with Apple. When the Apple Account already has a Kesta account
    /// nothing changes yet: ask the athlete, then `joinExistingAccount()` or `cancelJoin()`.
    func connectApple(idToken: String, rawNonce: String) async throws(AccountLinkError) -> AccountLinkOutcome {
        guard connectivity.isOnline else { throw .offline }
        // First launch offline: there's no account to link until now.
        if account.uid == nil {
            await beginAccount()
            guard account.uid != nil else { throw .unavailable }
        }
        return try await account.linkApple(idToken: idToken, rawNonce: rawNonce)
    }

    /// The athlete would rather not join the account `connectApple` found.
    func cancelJoin() { account.forgetJoin() }

    /// Moves this iPhone into the account `connectApple` found. Sessions, fitness and built
    /// workouts from both are kept together; if both have a plan, the athlete chooses on Today
    /// (`PlanSync.State.conflict`). Until the new account is signed in, a failure leaves this
    /// iPhone where it was. Glasses have to be linked again.
    func joinExistingAccount() async throws(AccountLinkError) {
        guard connectivity.isOnline else { throw .offline }
        let leaving = account.accountToLeave()
        try await account.changing { () async throws(AccountLinkError) in
            // Workouts from the glasses live only in the account, so they're saved here first.
            // The glasses are unlinked while this iPhone may still do it: a link left behind would
            // keep sending workouts to an account nobody opens.
            do {
                try await lens.saveSessionsForNextAccount()
                try await lens.unlinkAll()
            } catch {
                LensSync.eraseSavedSessions()
                logger.error("Couldn't prepare to join an account: \(String(describing: UserStore.map(error)), privacy: .public)")
                throw UserStore.map(error) == .unavailable ? .offline : .failed
            }
            stopSync()
            let uid: String
            do throws(AccountLinkError) {
                uid = try await account.join()
            } catch {
                // Still in the old account, which has them all.
                LensSync.eraseSavedSessions()
                if let old = account.uid { await startSync(uid: old) }
                throw error
            }
            async let identified: Void = identityChanged(to: uid)
            await startSync(uid: uid)
            await identified
        }
        // Everything it held is on this iPhone and on its way to the new account.
        if let leaving { Task { await AccountDeletion.delete(leaving) } }
    }

    /// Onboarding on a new iPhone: brings back the training in an Apple Account. Returns whether a
    /// plan came back. If there was no Kesta account, the one on this iPhone is linked now.
    func restoreFromApple(idToken: String, rawNonce: String) async throws(AccountLinkError) -> Bool {
        if try await connectApple(idToken: idToken, rawNonce: rawNonce) == .existingAccount {
            try await joinExistingAccount()
        }
        guard !training.hasPlan else { return true }
        // Joined, but the plan didn't arrive (now, or on an earlier try).
        if case .failed = planSync.state, let uid = account.uid { await startSync(uid: uid) }
        guard !training.hasPlan else { return true }
        switch (store.state, planSync.state) {
        case (.failed(.unavailable), _), (_, .failed(.unavailable)): throw .offline
        case (.failed, _), (_, .failed): throw .failed
        default: return false
        }
    }

    // MARK: - Deleting everything

    enum DeletionError: Error, Equatable {
        /// Deleting needs the server, to be sure nothing is left there.
        case offline
        /// Part of the account may be left; trying again finishes the job.
        case incomplete
        /// The account is linked to Apple, so the athlete has to sign in with Apple once more, with
        /// the same Apple Account. Nothing has been deleted.
        case needsAppleSignIn
    }

    /// Deletes everything Kesta holds about the athlete: the account's documents, the linked
    /// glasses, the account itself with its link to Apple, and everything on this iPhone. Workouts
    /// saved to Apple Health stay there, where the athlete manages them. Then a fresh, empty
    /// account starts, so the app opens on onboarding.
    ///
    /// The server goes first: if any of it fails, this iPhone keeps its copy and a second try
    /// starts from a whole account.
    func deleteEverything(appleAuthorization: AppleAuthorization? = nil) async throws(DeletionError) {
        guard connectivity.isOnline else { throw .offline }
        try await account.changing { () async throws(DeletionError) in
            // The account Firebase remembers, also when this launch hasn't used it yet. Without one,
            // everything is on this iPhone.
            if account.hasAccount { await account.signInIfNeeded() }
            let uid = account.uid
            if uid != nil, account.isLinkedToApple {
                guard let appleAuthorization else { throw .needsAppleSignIn }
                do throws(AccountService.LeaveError) {
                    try await account.reauthenticate(appleAuthorization)
                } catch {
                    throw Self.deletionError(error)
                }
            }
            // Nothing more is written, here or there, while everything goes.
            conversation.shutDown()
            stopSync()
            if let uid {
                do throws(DeletionError) {
                    try await deleteAccount(uid: uid, appleAuthorization: appleAuthorization)
                } catch {
                    renewConversation()
                    training.forgetAccount()
                    await startSync(uid: uid)
                    throw error
                }
            }
            identityWillReset()
            await eraseThisIPhone()
            await beginAccount()
        }
    }

    private func deleteAccount(uid: String, appleAuthorization: AppleAuthorization?) async throws(DeletionError) {
        do {
            try await AccountDeletion.deleteData(uid: uid)
        } catch {
            let mapped = UserStore.map(error)
            logger.error("Deleting the account's data failed: \(String(describing: mapped), privacy: .public)")
            throw mapped == .unavailable ? .offline : .incomplete
        }
        if account.isLinkedToApple, let appleAuthorization { await account.revokeApple(appleAuthorization) }
        do throws(AccountService.LeaveError) {
            try await account.deleteAccount()
        } catch {
            throw Self.deletionError(error)
        }
    }

    private static func deletionError(_ error: AccountService.LeaveError) -> DeletionError {
        switch error {
        case .offline: .offline
        case .needsAppleSignIn: .needsAppleSignIn
        case .failed: .incomplete
        }
    }

    /// Everything Kesta keeps on this iPhone. A new file or setting must be removed here too.
    private func eraseThisIPhone() async {
        training.eraseAll()
        CoachThread.eraseAll()
        RouteStore.eraseAll()
        LensSync.eraseSavedSessions()
        OnboardingDraftStore().delete()
        SessionJournal.clear()
        interruptedSession = nil
        if FileManager.default.fileExists(atPath: CueVoice.defaultDirectory.path(percentEncoded: false)) {
            do {
                try FileManager.default.removeItem(at: CueVoice.defaultDirectory)
            } catch {
                logger.error("Couldn't remove the saved voice: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
        // Firestore's own copy goes at the next launch, the only time it can.
        FirebaseBootstrap.clearCacheAtNextLaunch()
        preferences.reset()
        EarlierVersion().forget()
        forgetMeasuring()
        developerSettings.reset()
        // The choice to share usage went with the rest, so the region's default applies again.
        analytics.setSharing(sharesUsage)
        crashes.setSharing(sharesUsage)
        continuesInCoach = false
        introducesPro = false
        renewConversation()
        await SessionActivityController.endLeftovers()
        await health.endAbandonedWorkout()
    }
}
