import FirebaseFirestore
import Foundation
import Observation
import os

/// The user's Firestore data. Layout and rules: docs/ARCHITECTURE.md §6 and firebase/firestore.rules.
@MainActor
@Observable
final class UserStore {
    enum State: Equatable {
        case idle
        case syncing
        /// The account document exists. `pendingSync` is true while a local write waits for the
        /// server to confirm it.
        case ready(pendingSync: Bool)
        case failed(StoreError)
    }

    enum StoreError: Error, Equatable {
        case permissionDenied
        case unavailable
        case unexpected(code: Int)
    }

    /// Bumped when the account document's shape changes. Must match firestore.rules.
    static let schemaVersion = 1

    private(set) var state: State = .idle
    private let database: Firestore
    @ObservationIgnored private var pendingCreate: Task<Void, Never>?
    /// Counts sign-outs, so an answer that arrives late for one account never changes the next.
    @ObservationIgnored private var epoch = 0
    private let logger = Logger(subsystem: "app.kesta", category: "Store")

    init(database: Firestore = Firestore.firestore()) {
        self.database = database
    }

    /// Makes sure `users/{uid}` exists, creating it on first launch. Safe to call on every launch.
    ///
    /// Returns once the document is known locally. A new document's server confirmation is
    /// tracked in the background, so launch never waits on the network.
    func ensureAccountDocument(uid: String) async {
        guard pendingCreate == nil else { return }
        state = .syncing
        let document = database.collection("users").document(uid)
        let epoch = epoch
        do {
            let snapshot = try await fetch(document)
            guard epoch == self.epoch else { return }
            if snapshot.exists {
                state = .ready(pendingSync: snapshot.metadata.hasPendingWrites)
                return
            }
            create(document)
        } catch {
            guard epoch == self.epoch else { return }
            fail(error, "Account document read failed")
        }
    }

    /// Forgets the account document, so `ensureAccountDocument(uid:)` runs again for the next
    /// account.
    func signOut() {
        epoch += 1
        pendingCreate?.cancel()
        pendingCreate = nil
        state = .idle
    }

    /// The server's copy, or the offline cache when the server can't be reached.
    private func fetch(_ document: DocumentReference) async throws -> DocumentSnapshot {
        do {
            return try await document.getDocument()
        } catch where Self.map(error) == .unavailable {
            return try await document.getDocument(source: .cache)
        }
    }

    /// Writes the account document. Firestore applies it to the local cache at once and the
    /// await returns when the server confirms it. The rules allow this create exactly once.
    private func create(_ document: DocumentReference) {
        state = .ready(pendingSync: true)
        let epoch = epoch
        pendingCreate = Task {
            defer { if epoch == self.epoch { pendingCreate = nil } }
            do {
                try await document.setData([
                    "createdAt": FieldValue.serverTimestamp(),
                    "schemaVersion": Self.schemaVersion,
                ])
                guard epoch == self.epoch else { return }
                state = .ready(pendingSync: false)
                logger.info("Created account document")
            } catch {
                guard epoch == self.epoch else { return }
                fail(error, "Account document create failed")
            }
        }
    }

    private func fail(_ error: any Error, _ message: StaticString) {
        let storeError = Self.map(error)
        state = .failed(storeError)
        logger.error("\(message): \(String(describing: storeError), privacy: .public)")
    }

    static func map(_ error: any Error) -> StoreError {
        let nsError = error as NSError
        guard nsError.domain == FirestoreErrorDomain else { return .unexpected(code: nsError.code) }
        switch FirestoreErrorCode.Code(rawValue: nsError.code) {
        case .permissionDenied: return .permissionDenied
        case .unavailable: return .unavailable
        default: return .unexpected(code: nsError.code)
        }
    }
}
