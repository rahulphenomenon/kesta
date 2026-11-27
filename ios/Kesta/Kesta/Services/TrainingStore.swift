import CoachKit
import Foundation
import Observation
import os
import TrainingKit

/// The athlete's profile and current plan, kept on this iPhone so the core loop works offline
/// (docs/ARCHITECTURE.md §1, design rule 4). Saved as one small JSON file in Application Support.
@MainActor
@Observable
final class TrainingStore {
    struct Snapshot: Codable, Equatable {
        var profile: AthleteProfile
        var block: TrainingBlock
        var notes: [PlanNote]
        /// Who shaped the plan. `nil` in plans saved before the coach planned.
        var authorship: PlanAuthorship?
        /// Finished sessions, newest first. Optional so older saves still load.
        var history: [CompletedSession]?
        /// The last change the rules made after a session, shown on Today until the session it
        /// changed has passed.
        var lastAdjustment: PlanAdjustment?
        /// Fitness measured since the plan started, oldest first.
        var fitnessHistory: [FitnessEstimate]?
        /// Workouts the athlete built, newest first.
        var workouts: [CustomWorkout]?
        /// The block this iPhone last saw in the account, so sync can tell a plan made here from
        /// one the account already had (`PlanSync`).
        var syncedBlockID: UUID?

        var sessions: [CompletedSession] { history ?? [] }
        var library: [CustomWorkout] { workouts ?? [] }

        /// The latest fitness: the newest test, or where the plan started.
        var currentFitness: FitnessEstimate { fitnessHistory?.last ?? block.startingFitness }
    }

    /// Where a change came from: this iPhone, or the account (another device).
    enum ChangeOrigin {
        case local
        case remote
    }

    private(set) var snapshot: Snapshot?
    /// The plan file exists but couldn't be read (the phone hasn't been unlocked since it
    /// started). Sync waits rather than treating it as "no plan".
    private(set) var isUnreadable = false
    /// What a plan keeps when it's replaced: finished sessions, fitness and built workouts
    /// belong to the athlete, not to one plan.
    @ObservationIgnored private var carried: (history: [CompletedSession], fitness: [FitnessEstimate], workouts: [CustomWorkout]) = ([], [], [])
    private let fileURL: URL
    private let logger = Logger(subsystem: "app.kesta", category: "TrainingStore")

    var hasPlan: Bool { snapshot != nil }

    init(fileURL: URL = TrainingStore.defaultURL) {
        self.fileURL = fileURL
        reload()
    }

    /// Reads the plan file. Safe to call again once the phone is unlocked.
    func reload() {
        switch Self.load(from: fileURL, logger: logger) {
        case .loaded(let loaded):
            snapshot = loaded
            isUnreadable = false
        case .missing:
            isUnreadable = false
        case .unreadable:
            isUnreadable = true
        }
    }

    /// Saves a new plan, keeping the athlete's finished sessions, fitness and built workouts.
    /// Returns false if it couldn't be written; the plan stays in memory.
    @discardableResult
    func save(profile: AthleteProfile, result: PlanResult, authorship: PlanAuthorship?) -> Bool {
        let history = snapshot?.history ?? carried.history
        let fitness = snapshot?.fitnessHistory ?? carried.fitness
        let workouts = snapshot?.workouts ?? carried.workouts
        var fresh = Snapshot(profile: profile, block: result.block, notes: result.notes, authorship: authorship)
        fresh.history = history.isEmpty ? nil : history
        fresh.fitnessHistory = fitness.isEmpty ? nil : fitness
        fresh.workouts = workouts.isEmpty ? nil : workouts
        return save(fresh)
    }

    /// Saves a snapshot as the current plan, replacing any other.
    @discardableResult
    func save(_ snapshot: Snapshot, origin: ChangeOrigin = .local) -> Bool {
        var snapshot = snapshot
        // Every change to the plan made here moves its revision on, so other devices take it
        // and the account never holds two different plans at one revision.
        if origin == .local, let previous = self.snapshot, previous.block.id == snapshot.block.id,
           snapshot.block.revision <= previous.block.revision {
            var before = previous.block
            var after = snapshot.block
            before.revision = 0
            after.revision = 0
            if before != after { snapshot.block.revision = previous.block.revision + 1 }
        }
        self.snapshot = snapshot
        isUnreadable = false
        onChange?(snapshot, origin)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            // Readable once the phone has been unlocked since it started, so a session that
            // saves while the phone is locked (a glasses import, a crash recovery) still lands.
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            logger.error("Couldn't save the plan: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    /// Fits the rest of the plan to a changed profile (a health clearance, say), from today.
    /// What already happened, the block's start, fitness and target, and history all stay.
    func replan(with profile: AthleteProfile, calendar: Calendar = .current) {
        guard var snapshot else { return }
        let revision = RuleBasedPlanner(calendar: calendar).replan(snapshot.block, for: profile, from: .now, guidance: snapshot.authorship?.guidance)
        snapshot.block = revision.block
        snapshot.profile = profile
        if !revision.notes.isEmpty { snapshot.notes = revision.notes }
        save(snapshot)
    }

    // MARK: - Editing the plan

    /// The plan before the last edit, so it can be undone. Kept in memory until the next edit.
    struct LastEdit: Equatable {
        var before: Snapshot
        var title: String
    }
    private(set) var lastEdit: LastEdit?

    /// What an edit would do, without changing anything. The rules decide (`RuleBasedPlanner`).
    func preview(_ edit: PlanEdit, today: Date = .now, calendar: Calendar = .current) -> Result<PlanEditResult, PlanEditRefusal> {
        guard let snapshot else { return .failure(.nothingToChange) }
        return RuleBasedPlanner(calendar: calendar).apply(edit, to: snapshot.block, profile: snapshot.profile, today: today, guidance: snapshot.authorship?.guidance)
    }

    /// What a new setup (machines, days, long day, longest session) would do from today on.
    func preview(profile: AthleteProfile, today: Date = .now, calendar: Calendar = .current) -> Result<PlanEditResult, PlanEditRefusal> {
        guard let snapshot else { return .failure(.nothingToChange) }
        guard !profile.modes.isEmpty else { return .failure(.noMachines) }
        guard !profile.availability.weekdays.isEmpty else { return .failure(.noDays) }
        let revision = RuleBasedPlanner(calendar: calendar).replan(snapshot.block, for: profile, from: today, guidance: snapshot.authorship?.guidance)
        return revision.isEmpty && profile == snapshot.profile ? .failure(.nothingToChange) : .success(PlanEditResult(revision: revision, profile: profile))
    }

    /// Applies a previewed edit; the plan before it can be restored with `undoLastEdit()`.
    func apply(_ result: PlanEditResult, title: String) {
        guard var snapshot else { return }
        lastEdit = LastEdit(before: snapshot, title: title)
        snapshot.block = result.revision.block
        snapshot.profile = result.profile
        snapshot.notes = result.revision.notes.isEmpty ? snapshot.notes : result.revision.notes
        save(snapshot)
    }

    func undoLastEdit() {
        guard let lastEdit, let current = snapshot else { return }
        var restored = current
        // Sessions finished since the edit stay finished, wherever they were done (here, on
        // the glasses, or on another iPhone).
        restored.block = lastEdit.before.block
        restored.profile = lastEdit.before.profile
        restored.notes = lastEdit.before.notes
        let done = Set(current.block.sessions.filter { $0.status == .completed }.map(\.id))
            .union(current.sessions.compactMap(\.record.plannedSessionID))
        for id in done {
            restored.block.mutateSession(id) { $0.status = .completed }
        }
        restored.block.revision = (snapshot?.block.revision ?? 0) + 1
        self.lastEdit = nil
        save(restored)
    }

    func dismissLastEdit() { lastEdit = nil }

    /// Records a rated session: marks it done, lets the rules adjust the next similar session,
    /// and keeps it in history. Returns what the rules changed.
    @discardableResult
    func complete(_ record: SessionRecord) -> PlanAdjustment? {
        guard var snapshot else { return nil }
        var record = record
        // A session recovered after the plan changed (Start over, a new block) belongs to no
        // session in this plan, so it can't move one.
        var orphan = false
        if let planned = record.plannedSessionID, !snapshot.block.sessions.contains(where: { $0.id == planned }) {
            record.plannedSessionID = nil
            orphan = true
        }
        var block = snapshot.block
        var adjustment: PlanAdjustment?
        if !orphan {
            (block, adjustment) = TrainingRules.adjust(snapshot.block, after: record)
        }
        snapshot.block = block
        snapshot.history = [CompletedSession(record: record, adjustment: adjustment)] + snapshot.sessions.filter { $0.id != record.id }
        // "As planned" changes nothing, so it doesn't hide a change still to come.
        if let adjustment, adjustment.kind != .asPlanned { snapshot.lastAdjustment = adjustment }
        save(snapshot)
        return adjustment
    }

    /// Changes a planned session, for example the test a fitness-test session uses.
    func updateSession(_ id: UUID, _ change: (inout PlannedSession) -> Void) {
        guard var snapshot else { return }
        snapshot.block.mutateSession(id, change)
        snapshot.block.revision += 1
        save(snapshot)
    }

    /// Records a fitness-test result. The block's first test resets where the plan starts, and
    /// the target with it; later tests show progress.
    func recordFitness(_ estimate: FitnessEstimate, fromSession id: UUID) {
        guard var snapshot else { return }
        let firstTest = snapshot.block.sessions.first { $0.benchmark != nil }?.id == id
        if firstTest {
            // The estimate the plan started from stays in the history, so progress shows
            // every point, not just the tests.
            let start = snapshot.block.startingFitness
            if !(snapshot.fitnessHistory ?? []).contains(where: { PlanSync.id(for: $0) == PlanSync.id(for: start) }) {
                snapshot.fitnessHistory = [start] + (snapshot.fitnessHistory ?? [])
            }
            snapshot.block.startingFitness = estimate
            snapshot.block.targetVO2Max = TrainingRules.targetVO2Max(starting: estimate.vo2Max, level: snapshot.block.level, weeks: snapshot.block.weeks.count)
        }
        snapshot.fitnessHistory = (snapshot.fitnessHistory ?? []) + [estimate]
        save(snapshot)
    }

    /// Adds the coach's note to a finished session.
    func attachNote(_ note: String, source: CoachSource, to id: UUID) {
        guard var snapshot, let index = snapshot.sessions.firstIndex(where: { $0.id == id }) else { return }
        var history = snapshot.sessions
        history[index].note = note
        history[index].noteSource = source
        snapshot.history = history
        save(snapshot)
    }

    /// Where a session sits in the athlete's training, for its opening line.
    func scriptContext(for session: PlannedSession) -> SessionScript.Context {
        guard let snapshot else { return .none }
        let sessions = snapshot.block.sessions
        let number = (sessions.firstIndex { $0.id == session.id } ?? 0) + 1
        let last = snapshot.sessions.map(\.record.endedAt).max()
        let days = last.map { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: $0), to: Calendar.current.startOfDay(for: .now)).day ?? 0 }
        return SessionScript.Context(number: number, total: sessions.count, daysSinceLast: days, isTest: session.benchmark != nil)
    }

    func completed(for plannedID: UUID) -> CompletedSession? {
        snapshot?.sessions.first { $0.record.plannedSessionID == plannedID }
    }

    /// Clears the plan so onboarding runs again. Finished sessions, fitness and built workouts
    /// stay with the athlete and join the next plan.
    func reset() {
        if let snapshot { carried = (snapshot.sessions, snapshot.fitnessHistory ?? [], snapshot.library) }
        snapshot = nil
        lastEdit = nil
        try? FileManager.default.removeItem(at: fileURL)
        onChange?(nil, .local)
    }

    /// Removes everything this iPhone holds: the plan, history, fitness and built workouts. Used
    /// when the athlete deletes their data, after the account's copy is gone, so nothing is sent.
    func eraseAll() {
        snapshot = nil
        lastEdit = nil
        carried = ([], [], [])
        isUnreadable = false
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: - Built workouts

    /// Adds a workout to the library, or updates it.
    func saveWorkout(_ workout: CustomWorkout) {
        guard var snapshot else { return }
        var library = snapshot.library.filter { $0.id != workout.id }
        library.insert(workout, at: 0)
        snapshot.workouts = library
        save(snapshot)
    }

    func deleteWorkout(_ id: UUID) {
        guard var snapshot else { return }
        snapshot.workouts = snapshot.library.filter { $0.id != id }
        save(snapshot)
    }

    // MARK: - From the account

    /// Adds what another device recorded: finished sessions, fitness and built workouts, by ID.
    /// Nothing local is lost; a session's note arrives if this iPhone had none. Planned sessions
    /// finished elsewhere are marked done here. Doesn't echo back to the account.
    func mergeFromAccount(history remoteHistory: [CompletedSession], fitness remoteFitness: [FitnessEstimate], workouts remoteWorkouts: [CustomWorkout]?) {
        guard var merged = snapshot else {
            // No plan yet: keep them for the plan onboarding makes.
            carried.history = Self.union(carried.history, remoteHistory)
            carried.fitness = Self.union(carried.fitness, remoteFitness)
            if let remoteWorkouts { carried.workouts = remoteWorkouts }
            return
        }
        merged.history = Self.union(merged.sessions, remoteHistory)
        let fitness = Self.union(merged.fitnessHistory ?? [], remoteFitness)
        merged.fitnessHistory = fitness.isEmpty ? nil : fitness
        if let remoteWorkouts { merged.workouts = remoteWorkouts.sorted { $0.updatedAt > $1.updatedAt } }
        for id in merged.sessions.compactMap(\.record.plannedSessionID) {
            merged.block.mutateSession(id) { $0.status = .completed }
        }
        if merged.history?.isEmpty == true { merged.history = nil }
        guard merged != snapshot else { return }
        save(merged, origin: .remote)
    }

    /// Takes the account's plan in place of this iPhone's: another device changed it. History
    /// stays the union of both.
    func adoptFromAccount(_ remote: PlanSync.RemotePlan) {
        var adopted = snapshot ?? Snapshot(profile: remote.profile, block: remote.block, notes: remote.notes, authorship: remote.authorship)
        if snapshot == nil {
            adopted.history = carried.history.isEmpty ? nil : carried.history
            adopted.fitnessHistory = carried.fitness.isEmpty ? nil : carried.fitness
            adopted.workouts = carried.workouts.isEmpty ? nil : carried.workouts
        }
        adopted.profile = remote.profile
        adopted.block = remote.block
        adopted.notes = remote.notes
        adopted.authorship = remote.authorship
        adopted.lastAdjustment = remote.lastAdjustment
        adopted.syncedBlockID = remote.block.id
        for id in adopted.sessions.compactMap(\.record.plannedSessionID) {
            adopted.block.mutateSession(id) { $0.status = .completed }
        }
        lastEdit = nil
        save(adopted, origin: .remote)
    }

    /// Records that the account now has this iPhone's block.
    func markSynced(blockID: UUID) {
        guard var marked = snapshot, marked.block.id == blockID, marked.syncedBlockID != blockID else { return }
        marked.syncedBlockID = blockID
        save(marked, origin: .remote)
    }

    /// Both lists, one entry per estimate, by the ID the account stores it under. The account's
    /// copy keeps dates to the microsecond only, so it never equals this iPhone's exactly.
    private static func union(_ local: [FitnessEstimate], _ remote: [FitnessEstimate]) -> [FitnessEstimate] {
        var byID: [String: FitnessEstimate] = [:]
        for estimate in remote { byID[PlanSync.id(for: estimate)] = estimate }
        for estimate in local { byID[PlanSync.id(for: estimate)] = estimate }
        return byID.values.sorted { $0.measuredAt < $1.measuredAt }
    }

    /// Both lists, one entry per session. Where both have it, the one with a note wins.
    private static func union(_ local: [CompletedSession], _ remote: [CompletedSession]) -> [CompletedSession] {
        var byID: [UUID: CompletedSession] = [:]
        for session in remote { byID[session.id] = session }
        for session in local {
            if let other = byID[session.id], session.note == nil, other.note != nil { continue }
            byID[session.id] = session
        }
        return byID.values.sorted { $0.record.endedAt > $1.record.endedAt }
    }

    /// Called after every change, so the plan can be synced and sent to the glasses. Set by the
    /// app environment.
    @ObservationIgnored var onChange: ((Snapshot?, ChangeOrigin) -> Void)?

    private enum Loaded {
        case loaded(Snapshot)
        case missing
        /// The file is there but locked by data protection.
        case unreadable
    }

    private static func load(from url: URL, logger: Logger) -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) { return .loaded(snapshot) }
        // History that can't be read must never cost the athlete their plan.
        if var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            object["history"] = nil
            object["lastAdjustment"] = nil
            if let trimmed = try? JSONSerialization.data(withJSONObject: object),
               let snapshot = try? JSONDecoder().decode(Snapshot.self, from: trimmed) {
                return .loaded(snapshot)
            }
        }
        // Unreadable: keep it aside rather than let the next save overwrite it, and let the
        // account restore the plan.
        let aside = url.deletingLastPathComponent().appending(path: "training-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        logger.error("The plan file couldn't be read and was set aside")
        return .missing
    }

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kesta/training.json")
    }
}

/// A finished session with what followed from it.
struct CompletedSession: Codable, Equatable, Identifiable, Sendable {
    var record: SessionRecord
    var adjustment: PlanAdjustment?
    var note: String?
    var noteSource: CoachSource?

    var id: UUID { record.id }
}

/// Who shaped a plan, and why, so the app can say so (ios/AGENTS.md, AI calls).
struct PlanAuthorship: Codable, Equatable, Sendable {
    var source: CoachSource
    var reason: String
    /// The coach's choices, reused when the plan is rebuilt. `nil` when the rules planned alone.
    var guidance: PlanGuidance?
    var promptVersion: Int
}
