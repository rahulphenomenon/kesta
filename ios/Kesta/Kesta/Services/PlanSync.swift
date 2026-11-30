import FirebaseFirestore
import Foundation
import Observation
import os
import TrainingKit

/// Keeps the athlete's plan, finished sessions, fitness and built workouts in the account, so
/// they survive a new iPhone and stay the same on every device (docs/ARCHITECTURE.md §6).
///
/// The iPhone's copy (`TrainingStore`) is the one the app runs on, so the core loop never waits
/// on the network; Firestore queues writes while offline.
///
/// - **Plan:** `users/{uid}/blocks/{blockId}` holds the block with its `revision`, and
///   `users/{uid}` points at the current one. The newer revision wins: a phone that was offline
///   takes the account's plan rather than overwriting it, and the rules refuse a lower revision.
///   A plan made on this iPhone while the account already had a different one is never
///   overwritten either way: the athlete chooses (`State.conflict`). Old blocks stay as history.
/// - **Finished sessions, fitness and built workouts:** one document each, under
///   `users/{uid}/history`, `fitness` and `workouts`. They merge by ID, so two devices never lose
///   or double a session.
@MainActor
@Observable
final class PlanSync {
    enum State: Equatable {
        case idle
        case syncing
        /// The account matches this iPhone. `pendingWrites` is true while Firestore still has
        /// local changes to send.
        case synced(pendingWrites: Bool)
        /// This iPhone made a plan while the account had another. Nothing is sent until the
        /// athlete picks one.
        case conflict(RemotePlan)
        case failed(UserStore.StoreError)
    }

    /// A plan as the account holds it.
    struct RemotePlan: Equatable {
        var profile: AthleteProfile
        var block: TrainingBlock
        var notes: [PlanNote]
        var authorship: PlanAuthorship?
        var lastAdjustment: PlanAdjustment?
        /// When the account's copy last changed.
        var updatedAt: Date?
    }

    /// Bumped when a document's shape changes. Must match firestore.rules.
    static let blockSchemaVersion = 2
    static let itemSchemaVersion = 1

    private(set) var state: State = .idle
    private let database: Firestore
    private let training: TrainingStore
    private let logger = Logger(subsystem: "app.kesta", category: "PlanSync")
    @ObservationIgnored private var uid: String?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    /// What the account holds, by document ID, as last seen or written (a fingerprint, see
    /// `fingerprint(_:)`). Only what differs is written, so a change sends one small document,
    /// not the whole history.
    @ObservationIgnored private var remoteHistory: [String: Data] = [:]
    @ObservationIgnored private var remoteFitness: [String: Data] = [:]
    @ObservationIgnored private var remoteWorkouts: [String: Data] = [:]
    @ObservationIgnored private var workoutsLoaded = false
    /// The block the account points at, as last read or written. Only a plan new to the account
    /// moves the pointer, so a phone that was offline can't pull the account back to an old plan.
    @ObservationIgnored private var accountPointer: UUID?
    /// The current block's document is listened to on its own, and changes with the pointer.
    @ObservationIgnored private var blockListener: Task<Void, Never>?
    @ObservationIgnored private var watchedBlockID: UUID?
    /// This iPhone and the account have been reconciled since sign-in, so a local change may
    /// go up. Until then a new plan waits, and can still meet the conflict choice.
    @ObservationIgnored private var reconciled = false
    /// Counts block writes, so an older write finishing late can't mark a newer one sent.
    @ObservationIgnored private var generation = 0

    init(training: TrainingStore, database: Firestore = Firestore.firestore()) {
        self.training = training
        self.database = database
    }

    private func user(_ uid: String) -> DocumentReference { database.collection("users").document(uid) }

    // MARK: - Start

    /// Reconciles this iPhone with the account, then keeps listening for other devices'
    /// changes. Call after the account document exists. Safe to call again after a failure.
    func start(uid: String) async {
        if case .syncing = state, self.uid == uid { return }
        if self.uid != uid { stopListening() }
        self.uid = uid
        // A locked plan file isn't "no plan": wait until it can be read.
        guard !training.isUnreadable else {
            state = .idle
            return
        }
        state = .syncing
        do {
            let account = try await fetch(user(uid))
            let pointer = (account.data()?["currentBlockId"] as? String).flatMap(UUID.init(uuidString:))
            accountPointer = pointer
            var remote: RemotePlan?
            if let pointer { remote = try await fetchPlan(blockID: pointer, uid: uid) }
            try await loadItems(uid: uid)
            reconcile(with: remote)
            // Sessions, fitness and workouts only this iPhone has go up too.
            if let local = training.snapshot { pushItems(local, uid: uid) }
            listen(uid: uid)
        } catch {
            fail(error, "Plan sync start failed")
        }
    }

    /// Decides between this iPhone's plan and the account's.
    private func reconcile(with remote: RemotePlan?) {
        reconciled = true
        guard let remote else {
            // Nothing in the account yet: this iPhone's plan goes up.
            if let local = training.snapshot { pushPlan(local) } else { state = .synced(pendingWrites: false) }
            return
        }
        guard let local = training.snapshot else {
            training.adoptFromAccount(remote)
            logger.info("Restored the plan from the account")
            state = .synced(pendingWrites: false)
            return
        }
        if local.block.id == remote.block.id {
            if remote.block.revision > local.block.revision {
                training.adoptFromAccount(remote)
                logger.info("Took the account's newer plan")
                state = .synced(pendingWrites: false)
            } else {
                // The same plan, as new or newer here: send it, which also catches a write that
                // failed or happened before sign-in.
                pushPlan(local)
            }
        } else if local.syncedBlockID == local.block.id {
            // This iPhone's plan was the account's, and another device has started a new plan
            // since: the account moved on, so this iPhone follows.
            training.adoptFromAccount(remote)
            logger.info("Took the plan another device started")
            state = .synced(pendingWrites: false)
        } else {
            // This iPhone made a plan the account has never had (onboarding offline, or before
            // a restore finished), and the account has another: the athlete chooses.
            reconciled = false
            state = .conflict(remote)
            logger.notice("This iPhone and the account have different plans")
        }
    }

    // MARK: - Two plans

    /// Keeps this iPhone's plan. The account's plan stays in the account's history.
    func keepThisPlan() {
        guard case .conflict = state, let local = training.snapshot else { return }
        reconciled = true
        state = .syncing
        pushPlan(local)
    }

    /// Takes the account's plan. Sessions finished on this iPhone stay in history.
    func useAccountPlan() {
        guard case .conflict(let remote) = state else { return }
        reconciled = true
        training.adoptFromAccount(remote)
        state = .synced(pendingWrites: false)
    }

    // MARK: - Writing

    /// Writes a local change to the account. Called after every change on this iPhone.
    func push(_ snapshot: TrainingStore.Snapshot?) {
        guard let uid else { return }
        if let snapshot {
            pushItems(snapshot, uid: uid)
            switch state {
            case .conflict, .idle, .syncing: return
            case .synced: pushPlan(snapshot)
            // A failure before reconciling must not send a plan the account may disagree with;
            // the next start decides.
            case .failed: if reconciled { pushPlan(snapshot) }
            }
        } else {
            // Start over: the plan leaves the account; finished sessions, fitness and built
            // workouts stay with the athlete.
            let batch = database.batch()
            batch.updateData([
                "profile": FieldValue.delete(),
                "currentBlockId": FieldValue.delete(),
                "updatedAt": FieldValue.serverTimestamp(),
            ], forDocument: user(uid))
            accountPointer = nil
            commit(batch, "Start over sync failed")
        }
    }

    private func pushPlan(_ snapshot: TrainingStore.Snapshot) {
        guard let uid else { return }
        let blockID = snapshot.block.id
        let batch = database.batch()
        do {
            var blockData: [String: Any] = [
                "schemaVersion": Self.blockSchemaVersion,
                "updatedAt": FieldValue.serverTimestamp(),
                "revision": snapshot.block.revision,
                "block": try Firestore.Encoder().encode(snapshot.block),
                "profile": try Firestore.Encoder().encode(snapshot.profile),
                "notes": try snapshot.notes.map { try Firestore.Encoder().encode(NoteBox(note: $0))["note"] as Any },
            ]
            if let authorship = snapshot.authorship {
                blockData["authorship"] = try Firestore.Encoder().encode(authorship)
            }
            if let adjustment = snapshot.lastAdjustment {
                blockData["lastAdjustment"] = try Firestore.Encoder().encode(adjustment)
            }
            batch.setData(blockData, forDocument: user(uid).collection("blocks").document(blockID.uuidString))
            if accountPointer != blockID {
                batch.updateData([
                    "profile": try Firestore.Encoder().encode(snapshot.profile),
                    "currentBlockId": blockID.uuidString,
                    "updatedAt": FieldValue.serverTimestamp(),
                ], forDocument: user(uid))
            }
        } catch {
            logger.error("Couldn't encode the plan: \(String(describing: type(of: error)), privacy: .public)")
            state = .failed(.unexpected(code: -1))
            return
        }
        if accountPointer != blockID { pointerChanged(blockID, uid: uid) }
        generation += 1
        let current = generation
        // Firestore applies the batch to its cache at once; the await returns when the server
        // confirms it, which may be much later when offline.
        state = .synced(pendingWrites: true)
        training.markSynced(blockID: blockID)
        Task {
            do {
                try await batch.commit()
                guard current == generation else { return }
                state = .synced(pendingWrites: false)
                logger.info("Plan synced")
            } catch {
                // Refused: most likely another device wrote a newer revision. Take it.
                if UserStore.map(error) == .permissionDenied, let remote = try? await fetchPlan(blockID: blockID, uid: uid),
                   remote.block.revision > (training.snapshot?.block.revision ?? 0) {
                    training.adoptFromAccount(remote)
                    state = .synced(pendingWrites: false)
                    logger.notice("Took a newer plan the account already had")
                    return
                }
                guard current == generation else { return }
                fail(error, "Plan sync write failed")
            }
        }
    }

    /// Writes the finished sessions, fitness and built workouts the account doesn't have yet,
    /// one document each.
    private func pushItems(_ snapshot: TrainingStore.Snapshot, uid: String) {
        let root = user(uid)
        // Each kind goes in its own batches, so a document the account refuses holds back
        // only its own kind, and only that kind is sent again.
        var history = Batches(database: database)
        for session in snapshot.sessions {
            let id = session.id.uuidString
            guard let print = Self.fingerprint(session), remoteHistory[id] != print,
                  let data = try? Firestore.Encoder().encode(session) else { continue }
            history.next().setData(item("session", data), forDocument: root.collection("history").document(id))
            remoteHistory[id] = print
        }
        var fitness = Batches(database: database)
        for estimate in snapshot.fitnessHistory ?? [] {
            let id = Self.id(for: estimate)
            guard let print = Self.fingerprint(estimate), remoteFitness[id] != print,
                  let data = try? Firestore.Encoder().encode(estimate) else { continue }
            fitness.next().setData(item("estimate", data), forDocument: root.collection("fitness").document(id))
            remoteFitness[id] = print
        }
        // The library mirrors this iPhone once the account's copy has loaded, so a workout
        // deleted here goes from the account too.
        var workouts = Batches(database: database)
        if workoutsLoaded {
            let local = Dictionary(snapshot.library.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
            for (id, workout) in local {
                guard let print = Self.fingerprint(workout), remoteWorkouts[id] != print,
                      let data = try? Firestore.Encoder().encode(workout) else { continue }
                workouts.next().setData(item("workout", data), forDocument: root.collection("workouts").document(id))
                remoteWorkouts[id] = print
            }
            for id in remoteWorkouts.keys where local[id] == nil {
                workouts.next().deleteDocument(root.collection("workouts").document(id))
                remoteWorkouts[id] = nil
            }
        }
        for batch in history.all { commit(batch, "History sync failed", resending: .history) }
        for batch in fitness.all { commit(batch, "Fitness sync failed", resending: .fitness) }
        for batch in workouts.all { commit(batch, "Workout sync failed", resending: .workouts) }
    }

    /// Write batches of at most 400 writes (Firestore takes 500).
    private struct Batches {
        let database: Firestore
        private(set) var all: [WriteBatch] = []
        private var writes = 0

        init(database: Firestore) { self.database = database }

        mutating func next() -> WriteBatch {
            if writes % 400 == 0 { all.append(database.batch()) }
            writes += 1
            return all[all.count - 1]
        }
    }

    /// A value as the account keeps it: dates to the millisecond, keys in order. Firestore
    /// stores dates to the microsecond, so a value read back never equals this iPhone's exactly;
    /// comparing fingerprints stops every change from rewriting the whole history.
    static func fingerprint(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Int64((date.timeIntervalSince1970 * 1000).rounded()))
        }
        return try? encoder.encode(value)
    }

    private func item(_ key: String, _ value: [String: Any]) -> [String: Any] {
        ["schemaVersion": Self.itemSchemaVersion, "updatedAt": FieldValue.serverTimestamp(), key: value]
    }

    private enum Items { case history, fitness, workouts }

    private func commit(_ batch: WriteBatch, _ message: StaticString, resending items: Items? = nil) {
        Task {
            do {
                try await batch.commit()
            } catch {
                logger.error("\(message): \(String(describing: UserStore.map(error)), privacy: .public)")
                // Sent again with the next change, or the next start.
                switch items {
                case .history: remoteHistory = [:]
                case .fitness: remoteFitness = [:]
                case .workouts: remoteWorkouts = [:]
                case nil: break
                }
            }
        }
    }

    /// A stable ID for a fitness estimate: when, and from what.
    static func id(for estimate: FitnessEstimate) -> String {
        let source: String = switch estimate.source {
        case .lab: "lab"
        case .benchmark(let test): "test-\(test.rawValue)"
        case .appleHealth: "health"
        case .heartRateRatio: "hr-ratio"
        case .nonExercise: "answers"
        }
        return "\(Int((estimate.measuredAt.timeIntervalSince1970 * 1000).rounded()))-\(source)"
    }

    // MARK: - Listening

    /// Other devices' changes: the newest plan, and every finished session, estimate and
    /// built workout.
    private func listen(uid: String) {
        guard listeners.isEmpty else { return }
        let root = user(uid)
        // The account's pointer says which plan is current; that block's document carries
        // its edits.
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.snapshots {
                    guard !snapshot.metadata.hasPendingWrites else { continue }
                    let pointer = (snapshot.data()?["currentBlockId"] as? String).flatMap(UUID.init(uuidString:))
                    self?.pointerChanged(pointer, uid: uid)
                }
            } catch {
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.collection("history").snapshots {
                    self?.itemsChanged(history: snapshot.documents)
                }
            } catch {
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.collection("fitness").snapshots {
                    self?.itemsChanged(fitness: snapshot.documents)
                }
            } catch {
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.collection("workouts").snapshots {
                    self?.itemsChanged(workouts: snapshot.documents)
                }
            } catch {
                self?.listenerStopped(error)
            }
        })
    }

    private func pointerChanged(_ pointer: UUID?, uid: String) {
        accountPointer = pointer
        guard pointer != watchedBlockID else { return }
        blockListener?.cancel()
        watchedBlockID = pointer
        guard let pointer else { return }
        let block = user(uid).collection("blocks").document(pointer.uuidString)
        blockListener = Task { [weak self] in
            do {
                for try await snapshot in block.snapshots {
                    guard !snapshot.metadata.hasPendingWrites, let data = snapshot.data() else { continue }
                    self?.remoteBlockChanged(data)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        }
    }

    /// Forgets the account: listeners stop and nothing more is sent. Used when the athlete
    /// deletes their data; `start(uid:)` begins again with the next account.
    func signOut() {
        stopListening()
        uid = nil
        accountPointer = nil
        generation += 1
        state = .idle
    }

    private func stopListening() {
        listeners.forEach { $0.cancel() }
        listeners = []
        blockListener?.cancel()
        blockListener = nil
        watchedBlockID = nil
        reconciled = false
        remoteHistory = [:]
        remoteFitness = [:]
        remoteWorkouts = [:]
        workoutsLoaded = false
    }

    private func listenerStopped(_ error: any Error) {
        stopListening()
        fail(error, "Plan listener stopped")
    }

    private func remoteBlockChanged(_ data: [String: Any]) {
        guard let remote = try? Self.plan(from: data) else { return }
        switch state {
        case .conflict:
            state = .conflict(remote)
        case .synced, .failed:
            guard let local = training.snapshot else { return }
            if remote.block.id == local.block.id {
                if remote.block.revision > local.block.revision { training.adoptFromAccount(remote) }
            } else if local.syncedBlockID == local.block.id {
                // Another device started a new plan.
                training.adoptFromAccount(remote)
            }
        case .idle, .syncing:
            break
        }
    }

    private func itemsChanged(history documents: [QueryDocumentSnapshot]) {
        let decoder = Firestore.Decoder()
        var sessions: [CompletedSession] = []
        for document in documents {
            guard let value = document.data()["session"], let session = try? decoder.decode(CompletedSession.self, from: value) else { continue }
            remoteHistory[document.documentID] = Self.fingerprint(session)
            sessions.append(session)
        }
        training.mergeFromAccount(history: sessions, fitness: [], workouts: nil)
    }

    private func itemsChanged(fitness documents: [QueryDocumentSnapshot]) {
        let decoder = Firestore.Decoder()
        var estimates: [FitnessEstimate] = []
        for document in documents {
            guard let value = document.data()["estimate"], let estimate = try? decoder.decode(FitnessEstimate.self, from: value) else { continue }
            remoteFitness[document.documentID] = Self.fingerprint(estimate)
            estimates.append(estimate)
        }
        training.mergeFromAccount(history: [], fitness: estimates, workouts: nil)
    }

    private func itemsChanged(workouts documents: [QueryDocumentSnapshot]) {
        let decoder = Firestore.Decoder()
        var workouts: [String: CustomWorkout] = [:]
        for document in documents {
            guard let value = document.data()["workout"], let workout = try? decoder.decode(CustomWorkout.self, from: value) else { continue }
            workouts[document.documentID] = workout
        }
        let firstLoad = !workoutsLoaded
        remoteWorkouts = workouts.compactMapValues { Self.fingerprint($0) }
        workoutsLoaded = true
        if firstLoad, let local = training.snapshot {
            // Workouts built here before the account's copy loaded join it.
            let merged = Dictionary(local.library.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first }).merging(workouts) { mine, theirs in
                mine.updatedAt >= theirs.updatedAt ? mine : theirs
            }
            training.mergeFromAccount(history: [], fitness: [], workouts: Array(merged.values))
            if let updated = training.snapshot, let uid { pushItems(updated, uid: uid) }
        } else {
            training.mergeFromAccount(history: [], fitness: [], workouts: Array(workouts.values))
        }
    }

    // MARK: - Reading

    /// Finished sessions, fitness and built workouts already in the account, before deciding
    /// between plans, so a restore arrives whole.
    private func loadItems(uid: String) async throws {
        let root = user(uid)
        let history = try await fetch(root.collection("history"))
        let fitness = try await fetch(root.collection("fitness"))
        itemsChanged(history: history.documents)
        itemsChanged(fitness: fitness.documents)
    }

    private func fetchPlan(blockID: UUID, uid: String) async throws -> RemotePlan? {
        let document = try await fetch(user(uid).collection("blocks").document(blockID.uuidString))
        guard let data = document.data() else { return nil }
        return try Self.plan(from: data)
    }

    private static func plan(from data: [String: Any]) throws -> RemotePlan? {
        guard data["schemaVersion"] as? Int == blockSchemaVersion, let blockData = data["block"], let profileData = data["profile"] else { return nil }
        let decoder = Firestore.Decoder()
        return RemotePlan(
            profile: try decoder.decode(AthleteProfile.self, from: profileData),
            block: try decoder.decode(TrainingBlock.self, from: blockData),
            notes: try (data["notes"] as? [Any] ?? []).map { try decoder.decode(NoteBox.self, from: ["note": $0]).note },
            authorship: try data["authorship"].map { try decoder.decode(PlanAuthorship.self, from: $0) },
            lastAdjustment: data["lastAdjustment"].flatMap { try? decoder.decode(PlanAdjustment.self, from: $0) },
            updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue()
        )
    }

    /// The server's copy, or the offline cache when the server can't be reached.
    private func fetch(_ document: DocumentReference) async throws -> DocumentSnapshot {
        do {
            return try await document.getDocument()
        } catch where UserStore.map(error) == .unavailable {
            return try await document.getDocument(source: .cache)
        }
    }

    private func fetch(_ query: Query) async throws -> QuerySnapshot {
        do {
            return try await query.getDocuments()
        } catch where UserStore.map(error) == .unavailable {
            return try await query.getDocuments(source: .cache)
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
