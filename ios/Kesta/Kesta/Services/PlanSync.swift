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
///   At the same revision the account's copy wins, so two devices that both changed the plan
///   offline end on the same one. A plan made on this iPhone while the account already had a
///   different one is never overwritten either way: the athlete chooses (`State.conflict`). Old
///   blocks stay as history.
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

    /// Called when the server turns the athlete's training away, with Firestore's error code. Set by
    /// the app environment.
    @ObservationIgnored var onRefused: ((Int) -> Void)?

    /// Whether the athlete's training is safe in the account, in the words Settings uses.
    enum BackupStatus: Equatable {
        /// Everything is there, as of the date (`nil` when it's not known since launch).
        case upToDate(Date?)
        /// Not everything has reached the account yet; it goes by itself.
        case waitingForNetwork
        /// Something isn't there, and won't be without another try or, with two plans, a choice.
        case failed
        /// The account's plan was written by a newer Kesta. Finished sessions still go up; the
        /// plan doesn't, so an old copy can't replace it.
        case needsUpdate
    }

    /// A plan as the account holds it.
    struct RemotePlan: Equatable {
        var profile: AthleteProfile
        var block: TrainingBlock
        var notes: [PlanNote]
        var authorship: PlanAuthorship?
        var lastAdjustment: PlanAdjustment?
        /// When the account's copy last changed. `nil` until the server has confirmed it.
        var updatedAt: Date?
        /// The time zone its days are in. Read from the account, they're moved to this iPhone's.
        var timeZone: String?

        /// The same plan with its days in another time zone (`PlanTimeZone`).
        func reanchored(to new: TimeZone) -> RemotePlan {
            let old = timeZone.flatMap(TimeZone.init(identifier:))
            var moved = self
            moved.block = block.reanchored(from: old, to: new)
            moved.profile = profile.reanchored(from: old, to: new)
            moved.lastAdjustment = lastAdjustment?.reanchored(from: old, to: new)
            moved.timeZone = new.identifier
            return moved
        }
    }

    private enum ReadError: Error {
        /// Written by a newer version of Kesta, in a shape this one doesn't know.
        case newerVersion
    }

    /// Bumped when a document's shape changes. Must match firestore.rules.
    static let blockSchemaVersion = 2
    static let itemSchemaVersion = 1
    /// The account keeps a plan's days in GMT whatever time zone the iPhone is in, so two devices
    /// in different places write the same plan the same way and never fight over it.
    private static let accountTimeZone = TimeZone.gmt

    private(set) var state: State = .idle
    /// The account's plan needs a newer Kesta. Until then it's neither shown nor replaced.
    private(set) var needsUpdate = false
    /// Batches of sessions, estimates and workouts still on their way to the account.
    private(set) var pendingItems = 0
    /// Documents the account refused since the last start.
    private(set) var refusedItems = 0
    private(set) var lastBackup: Date?

    private let database: Firestore
    private let training: TrainingStore
    private let logger = Logger(subsystem: "app.kesta", category: "PlanSync")
    @ObservationIgnored private var uid: String?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var history = Shelf<CompletedSession>()
    @ObservationIgnored private var fitness = Shelf<FitnessEstimate>()
    @ObservationIgnored private var workouts = Shelf<CustomWorkout>()
    @ObservationIgnored private var workoutsLoaded = false
    /// The block the account points at, as last read or written. Only a plan new to the account
    /// moves the pointer, so a phone that was offline can't pull the account back to an old plan.
    @ObservationIgnored private var accountPointer: UUID?
    /// The current block's document is listened to on its own, and changes with the pointer.
    @ObservationIgnored private var blockListener: Task<Void, Never>?
    @ObservationIgnored private var watchedBlockID: UUID?
    /// The plan as last written to the account or seen there, so a change to something else
    /// doesn't write it again.
    @ObservationIgnored private var accountPlan: TrainingStore.Snapshot?
    /// This iPhone and the account have been reconciled since sign-in, so a local change may
    /// go up. Until then a new plan waits, and can still meet the conflict choice.
    @ObservationIgnored private var reconciled = false
    /// Counts block writes, so an older write finishing late can't mark a newer one sent.
    @ObservationIgnored private var generation = 0
    /// Counts sign-outs and stops. Work that waited on the network checks it before going on, so
    /// nothing meant for one account lands in the next.
    @ObservationIgnored private var epoch = 0

    init(training: TrainingStore, database: Firestore = Firestore.firestore()) {
        self.training = training
        self.database = database
    }

    var backupStatus: BackupStatus {
        if needsUpdate { return .needsUpdate }
        switch state {
        case .conflict: return .failed
        case .failed(.unavailable): return .waitingForNetwork
        case .failed: return .failed
        case .idle, .syncing, .synced(pendingWrites: true): return .waitingForNetwork
        case .synced(pendingWrites: false):
            if refusedItems > 0 { return .failed }
            return pendingItems > 0 ? .waitingForNetwork : .upToDate(lastBackup)
        }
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
        reconciled = false
        history.retryRefused()
        fitness.retryRefused()
        workouts.retryRefused()
        refusedItems = 0
        let epoch = epoch
        var loaded = false
        do {
            let account = try await fetch(user(uid))
            guard epoch == self.epoch else { return }
            let pointer = (account.data()?["currentBlockId"] as? String).flatMap(UUID.init(uuidString:))
            accountPointer = pointer
            // Sessions first: they merge whatever happens with the plan, so a plan that can't be
            // read never holds them back.
            try await loadItems(uid: uid, epoch: epoch)
            guard epoch == self.epoch else { return }
            loaded = true
            do {
                var remote: RemotePlan?
                if let pointer { remote = try await fetchPlan(blockID: pointer, uid: uid) }
                guard epoch == self.epoch else { return }
                // Started over while this was loading: the plan just read is the one that went.
                if accountPointer != pointer { remote = nil }
                needsUpdate = false
                reconcile(with: remote, uid: uid)
            } catch ReadError.newerVersion {
                guard epoch == self.epoch else { return }
                planNeedsUpdate()
            }
        } catch {
            guard epoch == self.epoch else { return }
            fail(error, "Plan sync start failed")
            // Without the account's sessions there's nothing to compare with; the next start
            // tries again.
            guard loaded else { return }
        }
        // Sessions, fitness and workouts only this iPhone has go up too.
        if let local = training.snapshot { pushItems(local, uid: uid) }
        listen(uid: uid)
    }

    /// Decides between this iPhone's plan and the account's.
    private func reconcile(with remote: RemotePlan?, uid: String) {
        reconciled = true
        guard let remote else {
            // Nothing in the account yet: this iPhone's plan goes up.
            if let local = training.snapshot { pushPlan(local) } else { matched() }
            return
        }
        guard let local = training.snapshot else {
            adopt(remote, uid: uid)
            logger.info("Restored the plan from the account")
            return
        }
        let known = local.account?.uid == uid ? local.account?.blockID : nil
        if local.block.id == remote.block.id {
            if remote.block.revision > local.block.revision {
                adopt(remote, uid: uid)
                logger.info("Took the account's newer plan")
            } else if remote.block.revision < local.block.revision {
                // Newer here: send it, which also catches a write that failed or happened before
                // sign-in.
                pushPlan(local)
            } else if Self.isSame(local, remote) {
                accountPlan = local
                // No date yet: this iPhone wrote it, and the server hasn't confirmed it.
                if remote.updatedAt == nil { state = .synced(pendingWrites: true) } else { matched() }
            } else {
                adopt(remote, uid: uid)
                logger.notice("Took the account's plan over another change made at the same time")
            }
        } else if known == local.block.id {
            // This iPhone's plan was the account's, and another device has started a new plan
            // since: the account moved on, so this iPhone follows.
            adopt(remote, uid: uid)
            logger.info("Took the plan another device started")
        } else if known == remote.block.id {
            // This iPhone had the account's plan and started a new one from it.
            pushPlan(local)
        } else {
            // This iPhone made a plan the account has never had (onboarding offline, or before
            // a restore finished), and the account has another: the athlete chooses.
            reconciled = false
            state = .conflict(remote)
            logger.notice("This iPhone and the account have different plans")
        }
    }

    private func adopt(_ remote: RemotePlan, uid: String) {
        training.adoptFromAccount(remote, uid: uid)
        accountPlan = training.snapshot
        reconciled = true
        matched()
    }

    /// The account and this iPhone hold the same plan.
    private func matched() {
        state = .synced(pendingWrites: false)
        lastBackup = .now
    }

    /// The account's plan is in a shape this version can't read. It stays as it is, and this
    /// iPhone's plan stays here, until Kesta is updated.
    private func planNeedsUpdate() {
        reconciled = false
        needsUpdate = true
        state = .failed(.unexpected(code: Self.newerVersionCode))
        logger.error("The account's plan needs a newer version of Kesta")
    }

    private static let newerVersionCode = -2

    // MARK: - Two plans

    /// Keeps this iPhone's plan. The account's plan stays in the account's history.
    func keepThisPlan() {
        guard case .conflict = state, var local = training.snapshot else { return }
        reconciled = true
        state = .syncing
        // Ahead of any copy the account may keep from an earlier time this plan was in it.
        local.block.revision += 1
        training.save(local, origin: .remote)
        pushPlan(local)
    }

    /// Takes the account's plan. Sessions finished on this iPhone stay in history.
    func useAccountPlan() {
        guard case .conflict(let remote) = state, let uid else { return }
        adopt(remote, uid: uid)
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
            accountPlan = nil
            // The account's plan is one this iPhone never took, or can't read: it stays.
            if case .conflict = state { return }
            if needsUpdate { return }
            // Start over: the plan leaves the account; finished sessions, fitness and built
            // workouts stay with the athlete.
            let batch = database.batch()
            batch.updateData([
                "profile": FieldValue.delete(),
                "currentBlockId": FieldValue.delete(),
                "updatedAt": FieldValue.serverTimestamp(),
            ], forDocument: user(uid))
            accountPointer = nil
            Task {
                do {
                    try await batch.commit()
                } catch {
                    logger.error("Start over sync failed: \(String(describing: UserStore.map(error)), privacy: .public)")
                }
            }
        }
    }

    private func pushPlan(_ snapshot: TrainingStore.Snapshot) {
        guard let uid else { return }
        let blockID = snapshot.block.id
        // The change was to something else: a workout, or a note on a session.
        if accountPointer == blockID, let accountPlan, snapshot.block.revision == accountPlan.block.revision, Self.isSame(snapshot, accountPlan) {
            if case .syncing = state { matched() }
            return
        }
        let batch = database.batch()
        do {
            let plan = snapshot.reanchored(to: Self.accountTimeZone)
            var blockData: [String: Any] = [
                "schemaVersion": Self.blockSchemaVersion,
                "updatedAt": FieldValue.serverTimestamp(),
                "revision": plan.block.revision,
                "timeZone": Self.accountTimeZone.identifier,
                "block": try Firestore.Encoder().encode(plan.block),
                "profile": try Firestore.Encoder().encode(plan.profile),
                "notes": try plan.notes.map { try Firestore.Encoder().encode(NoteBox(note: $0))["note"] as Any },
            ]
            if let authorship = plan.authorship {
                blockData["authorship"] = try Firestore.Encoder().encode(authorship)
            }
            if let adjustment = plan.lastAdjustment {
                blockData["lastAdjustment"] = try Firestore.Encoder().encode(adjustment)
            }
            batch.setData(blockData, forDocument: user(uid).collection("blocks").document(blockID.uuidString))
            if accountPointer != blockID {
                batch.updateData([
                    "profile": try Firestore.Encoder().encode(plan.profile),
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
        accountPlan = snapshot
        generation += 1
        let current = generation
        let epoch = epoch
        // Firestore applies the batch to its cache at once; the await returns when the server
        // confirms it, which may be much later when offline.
        state = .synced(pendingWrites: true)
        Task {
            do {
                try await batch.commit()
                guard epoch == self.epoch else { return }
                training.markSynced(blockID: blockID, uid: uid)
                guard current == generation else { return }
                matched()
                logger.info("Plan synced")
            } catch {
                guard epoch == self.epoch else { return }
                await planRefused(error, blockID: blockID, uid: uid, generation: current, epoch: epoch)
            }
        }
    }

    /// The account refused the plan: most likely another device wrote a newer one, or changed the
    /// same revision first. Then this iPhone takes it.
    private func planRefused(_ error: any Error, blockID: UUID, uid: String, generation current: Int, epoch: Int) async {
        accountPlan = nil
        if UserStore.map(error) == .permissionDenied {
            do {
                let remote = try await fetchPlan(blockID: blockID, uid: uid)
                guard epoch == self.epoch else { return }
                if let remote, let local = training.snapshot, local.block.id == blockID, remote.block.revision >= local.block.revision {
                    adopt(remote, uid: uid)
                    logger.notice("Took a plan the account already had")
                    return
                }
            } catch ReadError.newerVersion {
                guard epoch == self.epoch else { return }
                return planNeedsUpdate()
            } catch {
                logger.error("Couldn't read the plan after a refusal: \(String(describing: UserStore.map(error)), privacy: .public)")
            }
        }
        guard epoch == self.epoch, current == generation else { return }
        fail(error, "Plan sync write failed")
    }

    /// Writes the finished sessions, fitness and built workouts the account doesn't have yet,
    /// one document each.
    private func pushItems(_ snapshot: TrainingStore.Snapshot, uid: String) {
        let root = user(uid)
        // Each kind goes in its own batches, so a document the account refuses holds back
        // only its own kind.
        send(snapshot.sessions.compactMap { session in
            write(session, id: session.id.uuidString, key: "session", to: root.collection("history"), on: &history)
        }, of: .history)
        send((snapshot.fitnessHistory ?? []).compactMap { estimate in
            write(estimate, id: Self.id(for: estimate), key: "estimate", to: root.collection("fitness"), on: &fitness)
        }, of: .fitness)
        // The library mirrors this iPhone once the account's copy has loaded, so a workout
        // deleted here goes from the account too.
        guard workoutsLoaded else { return }
        let collection = root.collection("workouts")
        var writes = snapshot.library.compactMap { workout in
            write(workout, id: workout.id.uuidString, key: "workout", to: collection, on: &workouts)
        }
        let kept = Set(snapshot.library.map(\.id.uuidString))
        for id in workouts.ids where !kept.contains(id) && !workouts.isRefused(id) {
            workouts.forget([id])
            writes.append(Write(id: id, document: collection.document(id), data: nil))
        }
        send(writes, of: .workouts)
    }

    private enum Items { case history, fitness, workouts }

    /// One document to set, or to delete when there's no data.
    private struct Write {
        let id: String
        let document: DocumentReference
        let data: [String: Any]?
    }

    /// The write that brings the account's copy of `value` up to date, if it needs one.
    private func write<Value: Codable & Equatable>(_ value: Value, id: String, key: String, to collection: CollectionReference, on shelf: inout Shelf<Value>) -> Write? {
        guard shelf.needsSending(value, id: id) else { return nil }
        do {
            return Write(id: id, document: collection.document(id), data: [
                "schemaVersion": Self.itemSchemaVersion,
                "updatedAt": FieldValue.serverTimestamp(),
                key: try Firestore.Encoder().encode(value),
            ])
        } catch {
            logger.error("Couldn't encode an item: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    /// Sends writes in batches of at most 100. Firestore takes 500, but a request can't be over
    /// 10 MB, and a long session's heart rate is large.
    private func send(_ writes: [Write], of items: Items) {
        for start in stride(from: 0, to: writes.count, by: 100) {
            commit(Array(writes[start..<min(start + 100, writes.count)]), of: items)
        }
    }

    /// Writes one batch. Firestore waits for the network by itself, so an error means the account
    /// refused it. One bad document refuses the whole batch, so then each goes on its own, and
    /// only the bad one is left out, until the next start.
    private func commit(_ writes: [Write], of items: Items) {
        let batch = database.batch()
        for write in writes {
            if let data = write.data {
                batch.setData(data, forDocument: write.document)
            } else {
                batch.deleteDocument(write.document)
            }
        }
        pendingItems += 1
        let epoch = epoch
        Task {
            var failure: (any Error)?
            do {
                try await batch.commit()
            } catch {
                failure = error
            }
            guard epoch == self.epoch else { return }
            pendingItems -= 1
            guard let failure else {
                lastBackup = .now
                return
            }
            logger.error("Sync refused \(writes.count, privacy: .public) documents: \(String(describing: UserStore.map(failure)), privacy: .public)")
            if writes.count > 1 {
                for write in writes { commit([write], of: items) }
            } else if let write = writes.first {
                refusedItems += 1
                switch items {
                case .history: history.refuse(write.id)
                case .fitness: fitness.refuse(write.id)
                case .workouts: workouts.refuse(write.id)
                }
            }
        }
    }

    /// What the account holds of one kind, by document ID, as last seen or written. Only what
    /// differs is written, so a change sends one small document, not the whole history.
    private struct Shelf<Value: Codable & Equatable> {
        private var prints: [String: Data] = [:]
        /// The values already compared, so a change to one session doesn't encode every other
        /// one again: comparing a value with itself costs next to nothing.
        private var checked: [String: Value] = [:]
        private var refused: Set<String> = []

        var ids: [String] { Array(prints.keys) }

        /// Whether the account lacks this version of the value. If so, it's taken as sent.
        mutating func needsSending(_ value: Value, id: String) -> Bool {
            if checked[id] == value || refused.contains(id) { return false }
            guard let print = PlanSync.fingerprint(value) else { return false }
            checked[id] = value
            guard prints[id] != print else { return false }
            prints[id] = print
            return true
        }

        mutating func received(_ value: Value, id: String) {
            prints[id] = PlanSync.fingerprint(value)
            checked[id] = nil
        }

        mutating func forget(_ ids: some Sequence<String>) {
            for id in ids {
                prints[id] = nil
                checked[id] = nil
            }
        }

        mutating func refuse(_ id: String) {
            forget([id])
            refused.insert(id)
        }

        func isRefused(_ id: String) -> Bool { refused.contains(id) }

        mutating func retryRefused() { refused = [] }
    }

    /// Whether this iPhone's plan and the account's are the same plan, wherever each keeps its
    /// days. A session done on one side only doesn't count (`AccountMerge.isSamePlan`).
    private static func isSame(_ local: TrainingStore.Snapshot, _ remote: RemotePlan) -> Bool {
        var other = TrainingStore.Snapshot(profile: remote.profile, block: remote.block, notes: remote.notes, authorship: remote.authorship)
        other.lastAdjustment = remote.lastAdjustment
        other.timeZone = remote.timeZone
        return isSame(local, other)
    }

    private static func isSame(_ one: TrainingStore.Snapshot, _ other: TrainingStore.Snapshot) -> Bool {
        let one = one.reanchored(to: accountTimeZone)
        let other = other.reanchored(to: accountTimeZone)
        return AccountMerge.isSamePlan(one.block, other.block)
            && AccountMerge.isSame(one.profile, other.profile)
            && one.notes == other.notes
            && one.authorship == other.authorship
            && AccountMerge.isSame(one.lastAdjustment, other.lastAdjustment)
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
                    guard !Task.isCancelled else { return }
                    guard !snapshot.metadata.hasPendingWrites else { continue }
                    let pointer = (snapshot.data()?["currentBlockId"] as? String).flatMap(UUID.init(uuidString:))
                    self?.pointerChanged(pointer, uid: uid)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.collection("history").snapshots {
                    guard !Task.isCancelled else { return }
                    self?.historyChanged(snapshot.documentChanges)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in root.collection("fitness").snapshots {
                    guard !Task.isCancelled else { return }
                    self?.fitnessChanged(snapshot.documentChanges)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        })
        listeners.append(Task { [weak self] in
            do {
                // With metadata, to hear when the server confirms the list or a write of ours.
                for try await snapshot in root.collection("workouts").snapshots(includeMetadataChanges: true) {
                    guard !Task.isCancelled else { return }
                    self?.workoutsChanged(snapshot, uid: uid)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        })
    }

    private func pointerChanged(_ pointer: UUID?, uid: String) {
        accountPointer = pointer
        guard pointer != watchedBlockID else { return }
        blockListener?.cancel()
        blockListener = nil
        watchedBlockID = pointer
        guard let pointer else { return }
        let block = user(uid).collection("blocks").document(pointer.uuidString)
        blockListener = Task { [weak self] in
            do {
                for try await snapshot in block.snapshots {
                    guard !Task.isCancelled else { return }
                    guard !snapshot.metadata.hasPendingWrites, let data = snapshot.data() else { continue }
                    self?.remoteBlockChanged(data, uid: uid)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerStopped(error)
            }
        }
    }

    /// Forgets the account: listeners stop and nothing more is sent. Used when the athlete
    /// deletes their data or joins another account; `start(uid:)` begins again with the next one.
    func signOut() {
        stopListening()
        uid = nil
        accountPointer = nil
        needsUpdate = false
        lastBackup = nil
        state = .idle
    }

    private func stopListening() {
        epoch += 1
        generation += 1
        listeners.forEach { $0.cancel() }
        listeners = []
        blockListener?.cancel()
        blockListener = nil
        watchedBlockID = nil
        reconciled = false
        accountPlan = nil
        history = Shelf()
        fitness = Shelf()
        workouts = Shelf()
        workoutsLoaded = false
        pendingItems = 0
        refusedItems = 0
    }

    private func listenerStopped(_ error: any Error) {
        stopListening()
        fail(error, "Plan listener stopped")
    }

    private func remoteBlockChanged(_ data: [String: Any], uid: String) {
        let remote: RemotePlan
        do {
            guard let plan = try Self.plan(from: data) else { return }
            remote = plan
        } catch ReadError.newerVersion {
            return planNeedsUpdate()
        } catch {
            logger.error("Couldn't read the account's plan: \(String(describing: type(of: error)), privacy: .public)")
            return
        }
        switch state {
        case .conflict:
            state = .conflict(remote)
        case .synced, .failed:
            guard reconciled, let local = training.snapshot else { return }
            if remote.block.id == local.block.id {
                if remote.block.revision > local.block.revision {
                    adopt(remote, uid: uid)
                } else if remote.block.revision == local.block.revision {
                    if Self.isSame(local, remote) {
                        // The server has this iPhone's plan, whichever launch sent it.
                        training.markSynced(blockID: local.block.id, uid: uid)
                        matched()
                    } else {
                        adopt(remote, uid: uid)
                        logger.notice("Took the account's plan over another change made at the same time")
                    }
                }
            } else if local.account?.uid == uid, local.account?.blockID == local.block.id {
                // Another device started a new plan.
                adopt(remote, uid: uid)
            }
        case .idle, .syncing:
            break
        }
    }

    private func historyChanged(_ changes: [DocumentChange]) {
        history.forget(changes.filter { $0.type == .removed }.map(\.document.documentID))
        merge(history: changes.filter { $0.type != .removed }.map(\.document))
    }

    private func fitnessChanged(_ changes: [DocumentChange]) {
        fitness.forget(changes.filter { $0.type == .removed }.map(\.document.documentID))
        merge(fitness: changes.filter { $0.type != .removed }.map(\.document))
    }

    private func merge(history documents: [QueryDocumentSnapshot]) {
        let sessions = documents.compactMap { document -> CompletedSession? in
            guard let session = Self.item(CompletedSession.self, "session", in: document) else { return nil }
            history.received(session, id: document.documentID)
            return session
        }
        if !sessions.isEmpty { training.mergeFromAccount(history: sessions) }
    }

    private func merge(fitness documents: [QueryDocumentSnapshot]) {
        let estimates = documents.compactMap { document -> FitnessEstimate? in
            guard let estimate = Self.item(FitnessEstimate.self, "estimate", in: document) else { return nil }
            fitness.received(estimate, id: document.documentID)
            return estimate
        }
        if !estimates.isEmpty { training.mergeFromAccount(fitness: estimates) }
    }

    private func workoutsChanged(_ snapshot: QuerySnapshot, uid: String) {
        var remote: [CustomWorkout] = []
        var confirmed: Set<UUID> = []
        var seen: Set<String> = []
        for document in snapshot.documents {
            guard let workout = Self.item(CustomWorkout.self, "workout", in: document) else { continue }
            remote.append(workout)
            seen.insert(document.documentID)
            workouts.received(workout, id: document.documentID)
            if !document.metadata.hasPendingWrites { confirmed.insert(workout.id) }
        }
        workouts.forget(workouts.ids.filter { !seen.contains($0) })
        workoutsLoaded = true
        training.mergeFromAccount(workouts: remote, confirmed: confirmed, isComplete: !snapshot.metadata.isFromCache, uid: uid)
        // What was built, changed or deleted here before the account's copy loaded goes up now.
        if let updated = training.snapshot { pushItems(updated, uid: uid) }
    }

    // MARK: - Reading

    /// Finished sessions and fitness already in the account, before deciding between plans, so a
    /// restore arrives whole. Built workouts follow with their listener.
    private func loadItems(uid: String, epoch: Int) async throws {
        let root = user(uid)
        let sessions = try await fetch(root.collection("history"))
        guard epoch == self.epoch else { return }
        merge(history: sessions.documents)
        let estimates = try await fetch(root.collection("fitness"))
        guard epoch == self.epoch else { return }
        merge(fitness: estimates.documents)
    }

    private static func item<Value: Decodable>(_ type: Value.Type, _ key: String, in document: QueryDocumentSnapshot) -> Value? {
        guard let value = document.data()[key] else { return nil }
        return try? Firestore.Decoder().decode(type, from: value)
    }

    private func fetchPlan(blockID: UUID, uid: String) async throws -> RemotePlan? {
        let document = try await fetch(user(uid).collection("blocks").document(blockID.uuidString))
        guard let data = document.data() else { return nil }
        return try Self.plan(from: data)
    }

    /// Reads a block document. `nil` for one from before plans had revisions, which this
    /// iPhone's plan may replace.
    private static func plan(from data: [String: Any]) throws -> RemotePlan? {
        guard let version = data["schemaVersion"] as? Int, version >= blockSchemaVersion else { return nil }
        guard version == blockSchemaVersion else { throw ReadError.newerVersion }
        guard let blockData = data["block"], let profileData = data["profile"] else { return nil }
        let decoder = Firestore.Decoder()
        return RemotePlan(
            profile: try decoder.decode(AthleteProfile.self, from: profileData),
            block: try decoder.decode(TrainingBlock.self, from: blockData),
            notes: try (data["notes"] as? [Any] ?? []).map { try decoder.decode(NoteBox.self, from: ["note": $0]).note },
            authorship: try data["authorship"].map { try decoder.decode(PlanAuthorship.self, from: $0) },
            lastAdjustment: data["lastAdjustment"].flatMap { try? decoder.decode(PlanAdjustment.self, from: $0) },
            updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue(),
            timeZone: data["timeZone"] as? String
        ).reanchored(to: .current)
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
        switch storeError {
        case .unavailable: break
        case .permissionDenied: onRefused?(7)
        case .unexpected(let code): onRefused?(code)
        }
        logger.error("\(message): \(String(describing: storeError), privacy: .public)")
    }
}

/// Firestore encodes top-level values only as maps, so each note travels in a box.
private struct NoteBox: Codable {
    let note: PlanNote
}
