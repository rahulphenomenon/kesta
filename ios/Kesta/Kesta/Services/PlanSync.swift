import FirebaseFirestore
import Foundation
import Observation
import os
import TrainingKit

/// Keeps the athlete's profile and current plan in Firestore (docs/ARCHITECTURE.md §6).
///
/// The iPhone's copy (`TrainingStore`) is the one the app runs on, so the core loop never waits
/// on the network. Every local change is written through to Firestore; Firestore queues writes
/// while offline. On launch, an empty iPhone restores the plan from the account, and a plan the
/// account doesn't have yet is uploaded.
///
/// Layout: `users/{uid}` holds `profile` and `currentBlockId`;
/// `users/{uid}/blocks/{blockId}` holds the block, its notes and its authorship.
@MainActor
@Observable
final class PlanSync {
    enum State: Equatable {
        case idle
        case syncing
        /// The account matches this iPhone. `pendingWrites` is true while Firestore still has
        /// local changes to send.
        case synced(pendingWrites: Bool)
        case failed(UserStore.StoreError)
    }

    /// Bumped when a block document's shape changes. Must match firestore.rules.
    static let blockSchemaVersion = 1

    private(set) var state: State = .idle
    private let database: Firestore
    private let training: TrainingStore
    private let logger = Logger(subsystem: "app.kesta", category: "PlanSync")
    @ObservationIgnored private var uid: String?
    /// The block the account points at, as far as this iPhone knows.
    @ObservationIgnored private var remoteBlockID: String?
    @ObservationIgnored private var isRestoring = false

    init(training: TrainingStore, database: Firestore = Firestore.firestore()) {
        self.training = training
        self.database = database
    }

    /// Reconciles this iPhone with the account. Call after the account document exists.
    func start(uid: String) async {
        self.uid = uid
        state = .syncing
        let user = database.collection("users").document(uid)
        do {
            let snapshot = try await fetch(user)
            remoteBlockID = snapshot.data()?["currentBlockId"] as? String
            if let local = training.snapshot {
                // Write the local plan through on every start. It's one small write, and it
                // catches changes made before sign-in finished or a write that failed.
                push(local)
            } else if let remoteBlockID, let profileData = snapshot.data()?["profile"] {
                try await restore(blockID: remoteBlockID, profileData: profileData, user: user)
            } else {
                state = .synced(pendingWrites: false)
            }
        } catch {
            fail(error, "Plan sync start failed")
        }
    }

    /// Writes a local change to the account: the new plan, or its removal after Start over.
    func push(_ snapshot: TrainingStore.Snapshot?) {
        guard let uid, !isRestoring else { return }
        let user = database.collection("users").document(uid)
        let blocks = user.collection("blocks")
        let batch = database.batch()
        do {
            if let snapshot {
                let blockID = snapshot.block.id.uuidString
                var blockData: [String: Any] = [
                    "schemaVersion": Self.blockSchemaVersion,
                    "updatedAt": FieldValue.serverTimestamp(),
                    "block": try Firestore.Encoder().encode(snapshot.block),
                    "notes": try snapshot.notes.map { try Firestore.Encoder().encode(NoteBox(note: $0))["note"] as Any },
                ]
                if let authorship = snapshot.authorship {
                    blockData["authorship"] = try Firestore.Encoder().encode(authorship)
                }
                if !snapshot.sessions.isEmpty {
                    blockData["history"] = try snapshot.sessions.map { try Firestore.Encoder().encode($0) }
                }
                if let adjustment = snapshot.lastAdjustment {
                    blockData["lastAdjustment"] = try Firestore.Encoder().encode(adjustment)
                }
                if let fitness = snapshot.fitnessHistory, !fitness.isEmpty {
                    blockData["fitnessHistory"] = try fitness.map { try Firestore.Encoder().encode($0) }
                }
                batch.setData(blockData, forDocument: blocks.document(blockID))
                batch.updateData([
                    "profile": try Firestore.Encoder().encode(snapshot.profile),
                    "currentBlockId": blockID,
                    "updatedAt": FieldValue.serverTimestamp(),
                ], forDocument: user)
                if let old = remoteBlockID, old != blockID { batch.deleteDocument(blocks.document(old)) }
                remoteBlockID = blockID
            } else {
                // Start over: the old plan and profile leave the account too.
                if let old = remoteBlockID { batch.deleteDocument(blocks.document(old)) }
                batch.updateData([
                    "profile": FieldValue.delete(),
                    "currentBlockId": FieldValue.delete(),
                    "updatedAt": FieldValue.serverTimestamp(),
                ], forDocument: user)
                remoteBlockID = nil
            }
        } catch {
            logger.error("Couldn't encode the plan: \(String(describing: type(of: error)), privacy: .public)")
            state = .failed(.unexpected(code: -1))
            return
        }
        // Firestore applies the batch to its cache at once; the await returns when the server
        // confirms it, which may be much later when offline.
        state = .synced(pendingWrites: true)
        Task {
            do {
                try await batch.commit()
                state = .synced(pendingWrites: false)
                logger.info("Plan synced")
            } catch {
                fail(error, "Plan sync write failed")
            }
        }
    }

    private func restore(blockID: String, profileData: Any, user: DocumentReference) async throws {
        let blockSnapshot = try await fetch(user.collection("blocks").document(blockID))
        guard let data = blockSnapshot.data(), let blockData = data["block"] else {
            state = .synced(pendingWrites: false)
            return
        }
        let decoder = Firestore.Decoder()
        let profile = try decoder.decode(AthleteProfile.self, from: profileData)
        let block = try decoder.decode(TrainingBlock.self, from: blockData)
        let notes = try (data["notes"] as? [Any] ?? []).map { try decoder.decode(NoteBox.self, from: ["note": $0]).note }
        let authorship = try data["authorship"].map { try decoder.decode(PlanAuthorship.self, from: $0) }
        // Finished sessions are a bonus: if they can't be read, the plan still restores.
        let history = (data["history"] as? [Any])?.compactMap { try? decoder.decode(CompletedSession.self, from: $0) }
        let lastAdjustment = data["lastAdjustment"].flatMap { try? decoder.decode(PlanAdjustment.self, from: $0) }
        let fitnessHistory = (data["fitnessHistory"] as? [Any])?.compactMap { try? decoder.decode(FitnessEstimate.self, from: $0) }
        isRestoring = true
        defer { isRestoring = false }
        training.save(TrainingStore.Snapshot(profile: profile, block: block, notes: notes, authorship: authorship, history: history, lastAdjustment: lastAdjustment, fitnessHistory: fitnessHistory))
        state = .synced(pendingWrites: false)
        logger.info("Restored the plan from the account")
    }

    /// The server's copy, or the offline cache when the server can't be reached.
    private func fetch(_ document: DocumentReference) async throws -> DocumentSnapshot {
        do {
            return try await document.getDocument()
        } catch where UserStore.map(error) == .unavailable {
            return try await document.getDocument(source: .cache)
        }
    }

    private func fail(_ error: any Error, _ message: StaticString) {
        let storeError = UserStore.map(error)
        state = .failed(storeError)
        logger.error("\(message): \(String(describing: storeError), privacy: .public)")
    }
}

/// Firestore encodes top-level values only as maps, so each note travels in a box.
private struct NoteBox: Codable {
    let note: PlanNote
}
