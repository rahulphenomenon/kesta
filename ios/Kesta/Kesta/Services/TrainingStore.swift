import CoachKit
import Foundation
import Observation
import os
import ProductKit
import TrainingKit
import UIKit

/// The athlete's profile and current plan, kept on this iPhone so the core loop works offline
/// (docs/ARCHITECTURE.md §1, design rule 4). Saved as one JSON file in Application Support.
@MainActor
@Observable
final class TrainingStore {
    nonisolated struct Snapshot: Codable, Equatable, Sendable {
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
        /// What this iPhone knows the account holds (`PlanSync`).
        var account: AccountCopy?
        /// The time zone the plan's days are in: each is stored as the instant it starts there.
        /// `nil` in plans saved before Kesta kept it.
        var timeZone: String?

        var sessions: [CompletedSession] { history ?? [] }
        var library: [CustomWorkout] { workouts ?? [] }

        /// The latest fitness: the newest test, or where the plan started.
        var currentFitness: FitnessEstimate { fitnessHistory?.last ?? block.startingFitness }
    }

    /// What was in the account when this iPhone and it last agreed. It says whether a plan was
    /// made here or came from the account, and whether a workout that's on one side only was added
    /// or deleted. It counts for that account alone, so joining another one deletes nothing.
    nonisolated struct AccountCopy: Codable, Equatable, Sendable {
        var uid: String
        /// The plan the account confirmed.
        var blockID: UUID?
        /// The built workouts the account confirmed.
        var workouts: [UUID] = []
    }

    /// What a plan leaves behind when it's replaced: finished sessions, fitness and built
    /// workouts belong to the athlete, not to one plan. Kept in its own file until the next plan
    /// takes them, so closing Kesta in between loses nothing.
    nonisolated struct Kept: Codable, Equatable, Sendable {
        var history: [CompletedSession] = []
        var fitness: [FitnessEstimate] = []
        var workouts: [CustomWorkout] = []
        var account: AccountCopy?
        /// The easy days after pain or feeling unwell outlast the plan too.
        var easyOnlyUntil: Date?

        var isEmpty: Bool { self == Kept() }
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
    /// What the last plan left for the next one, while there is no plan.
    @ObservationIgnored private var carried = Kept()
    private let file: StoredFile<Snapshot>
    private let carriedFile: StoredFile<Kept>
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    private let logger = Logger(subsystem: "app.kesta", category: "TrainingStore")

    var hasPlan: Bool { snapshot != nil }

    init(fileURL: URL = TrainingStore.defaultURL) {
        file = StoredFile(url: fileURL)
        carriedFile = StoredFile(url: fileURL.deletingLastPathComponent().appending(path: "training-kept.json"))
        reload()
        observers = [
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .NSSystemTimeZoneDidChange).map({ _ in true }) {
                    self?.followTimeZone()
                }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification).map({ _ in true }) {
                    self?.file.flush()
                    self?.carriedFile.flush()
                }
            },
        ]
    }

    /// Reads the plan file. Safe to call again once the phone is unlocked.
    func reload() {
        switch Self.load(from: file.url, logger: logger) {
        case .loaded(let loaded):
            snapshot = loaded
            isUnreadable = false
            // This plan took over what was kept for it.
            carriedFile.remove()
        case .salvaged(let salvaged, let kept):
            isUnreadable = false
            snapshot = salvaged
            carried = kept
            // Written back at once, so the damaged file is set aside only once.
            if let salvaged { file.saveNow(salvaged) }
            if kept.isEmpty { carriedFile.remove() } else { carriedFile.saveNow(kept) }
        case .missing:
            isUnreadable = false
            if let data = try? Data(contentsOf: carriedFile.url) {
                carried = SalvagedTraining.kept(from: data)
            }
        case .unreadable:
            isUnreadable = true
        }
        followTimeZone()
    }

    /// Moves the plan's days to the time zone the iPhone is in now, so Tuesday's session stays on
    /// Tuesday after a flight. Nothing about the plan changes, so its revision stays and nothing
    /// is sent: the account keeps its days in GMT, the same from every device (`PlanSync`).
    func followTimeZone() {
        NSTimeZone.resetSystemTimeZone()
        let now = TimeZone.current
        guard let snapshot, snapshot.timeZone != now.identifier else { return }
        if var edit = lastEdit {
            edit.before = edit.before.reanchored(to: now)
            lastEdit = edit
        }
        save(snapshot.reanchored(to: now), origin: .remote)
    }

    /// Saves a new plan, keeping the athlete's finished sessions, fitness and built workouts.
    /// Returns false if it couldn't be written; the plan stays in memory.
    @discardableResult
    func save(profile: AthleteProfile, result: PlanResult, authorship: PlanAuthorship?) -> Bool {
        let history = snapshot?.history ?? carried.history
        let fitness = snapshot?.fitnessHistory ?? carried.fitness
        let workouts = snapshot?.workouts ?? carried.workouts
        var block = result.block
        // A new plan doesn't cut short the easy days after pain or feeling unwell.
        if let until = snapshot?.block.easyOnlyUntil ?? carried.easyOnlyUntil, until > .now {
            block.easyOnlyUntil = until
            block.keepEasy(from: block.startDate)
        }
        lastEdit = nil
        var fresh = Snapshot(profile: profile, block: block, notes: result.notes, authorship: authorship)
        fresh.history = history.isEmpty ? nil : history
        fresh.fitnessHistory = fitness.isEmpty ? nil : fitness
        fresh.workouts = workouts.isEmpty ? nil : workouts
        fresh.account = snapshot?.account ?? carried.account
        return save(fresh)
    }

    /// Saves a snapshot as the current plan, replacing any other.
    ///
    /// A new plan is on disk before this returns, and so is any change saved `immediately`; the
    /// rest is written in the background. Returns false if a write that had to land didn't; the
    /// change stays in memory and is tried again.
    @discardableResult
    func save(_ snapshot: Snapshot, origin: ChangeOrigin = .local, immediately: Bool = false) -> Bool {
        var snapshot = snapshot
        // A plan made just now has its days in the time zone the iPhone is in.
        if snapshot.timeZone == nil { snapshot.timeZone = TimeZone.current.identifier }
        let previous = self.snapshot
        // Every change to the plan made here moves its revision on, so other devices take it
        // and the account never holds two different plans at one revision.
        if origin == .local, let previous, previous.block.id == snapshot.block.id,
           snapshot.block.revision <= previous.block.revision, !snapshot.hasSamePlan(as: previous) {
            snapshot.block.revision = previous.block.revision + 1
        }
        self.snapshot = snapshot
        isUnreadable = false
        onChange?(snapshot, origin)
        guard immediately || previous?.block.id != snapshot.block.id else {
            file.save(snapshot)
            return true
        }
        let isSaved = file.saveNow(snapshot)
        if previous == nil, isSaved {
            // The plan has them now.
            carried = Kept()
            carriedFile.remove()
        }
        return isSaved
    }

    /// Fits the rest of the plan to a changed profile (a health clearance, say), from today.
    /// What already happened, the block's start, fitness and target, and history all stay.
    func replan(with profile: AthleteProfile, calendar: Calendar = .current) {
        guard var snapshot else { return }
        let revision = RuleBasedPlanner(calendar: calendar).replan(snapshot.block, for: profile, from: .now, guidance: snapshot.authorship?.guidance)
        snapshot.block = revision.block
        snapshot.profile = profile
        if !revision.notes.isEmpty { snapshot.notes = revision.notes }
        lastEdit = nil
        save(snapshot)
    }

    // MARK: - Editing the plan

    /// The plan before the last edit, so it can be undone. Kept in memory until the plan changes
    /// in any other way: undoing past that would also undo what came after, such as sessions
    /// made easy because something hurt.
    struct LastEdit: Equatable {
        /// Tells this edit from any other, so Undo on an old card can't undo a newer change.
        var id = UUID()
        var before: Snapshot
        var title: String
    }
    private(set) var lastEdit: LastEdit?
    /// Edits put back since launch, so the Coach thread can show an edit undone on the Plan tab.
    private(set) var undoneEdits: Set<UUID> = []

    /// What an edit would do, without changing anything. The rules decide (`RuleBasedPlanner`).
    func preview(_ edit: PlanEdit, today: Date = .now, calendar: Calendar = .current) -> Result<PlanEditResult, PlanEditRefusal> {
        guard let snapshot else { return .failure(.nothingToChange) }
        return RuleBasedPlanner(calendar: calendar).apply(edit, to: snapshot.block, profile: snapshot.profile, today: today, guidance: snapshot.authorship?.guidance)
            .map { result in
                var result = result
                result.basis = PlanEditBasis(block: snapshot.block, profile: snapshot.profile, edit: edit)
                return result
            }
    }

    /// What a new setup (machines, days, long day, longest session) would do from today on.
    func preview(profile: AthleteProfile, today: Date = .now, calendar: Calendar = .current) -> Result<PlanEditResult, PlanEditRefusal> {
        guard let snapshot else { return .failure(.nothingToChange) }
        guard !profile.modes.isEmpty else { return .failure(.noMachines) }
        guard !profile.availability.weekdays.isEmpty else { return .failure(.noDays) }
        let revision = RuleBasedPlanner(calendar: calendar).replan(snapshot.block, for: profile, from: today, guidance: snapshot.authorship?.guidance)
        guard !revision.isEmpty || profile != snapshot.profile else { return .failure(.nothingToChange) }
        return .success(PlanEditResult(revision: revision, profile: profile, basis: PlanEditBasis(block: snapshot.block, profile: snapshot.profile, edit: nil)))
    }

    /// A previewed edit as it would land now. The plan can move on while the athlete reads the
    /// preview (a session finishes, another device syncs), so the edit is worked out again from
    /// the plan as it is; applying the old one would put the old plan back.
    func refreshed(_ result: PlanEditResult, today: Date = .now, calendar: Calendar = .current) -> Result<PlanEditResult, PlanEditRefusal> {
        guard let snapshot, let basis = result.basis,
              basis.block != snapshot.block || basis.profile != snapshot.profile
        else { return .success(result) }
        if let edit = basis.edit { return preview(edit, today: today, calendar: calendar) }
        let profile = snapshot.profile.applying(changesFrom: basis.profile, to: result.profile)
        return preview(profile: profile, today: today, calendar: calendar)
    }

    /// Applies a previewed edit to the plan as it is now, or does nothing if the rules no longer
    /// allow it. The plan before it can be restored with `undoLastEdit()`.
    func apply(_ result: PlanEditResult, title: String, by changer: AnalyticsEvent.PlanChanger = .athlete) {
        guard var snapshot, case .success(let result) = refreshed(result) else { return }
        lastEdit = LastEdit(before: snapshot, title: title)
        snapshot.block = result.revision.block
        snapshot.profile = result.profile
        snapshot.notes = result.revision.notes.isEmpty ? snapshot.notes : result.revision.notes
        save(snapshot)
        track(.planChanged(by: changer))
    }

    func undoLastEdit() {
        guard let lastEdit, let current = snapshot else { return }
        var restored = current
        // Sessions finished since the edit stay finished, wherever they were done (here, on
        // the glasses, or on another iPhone).
        restored.block = lastEdit.before.block
        restored.profile = lastEdit.before.profile
        // Health answers belong to the athlete, not to the edit: Undo never puts old ones back.
        restored.profile.health = current.profile.health
        restored.notes = lastEdit.before.notes
        let done = Set(current.block.sessions.filter { $0.status == .completed }.map(\.id))
            .union(current.sessions.compactMap(\.record.plannedSessionID))
        for id in done {
            restored.block.mutateSession(id) { $0.status = .completed }
        }
        restored.block.revision = current.block.revision + 1
        undoneEdits.insert(lastEdit.id)
        self.lastEdit = nil
        save(restored)
        track(.planChangeUndone)
    }

    func dismissLastEdit() { lastEdit = nil }

    /// Records a finished session: marks it done, lets the rules adjust what's ahead, and keeps
    /// it in history with what they changed. Recording the same session again, once it's rated,
    /// never eases the plan twice. Returns whether it reached the disk; if not, it's in memory
    /// and recording it again tries once more.
    @discardableResult
    func complete(_ record: SessionRecord) -> Bool {
        guard var snapshot else { return false }
        var record = record
        // A session recovered after the plan changed (Start over, a new block) belongs to no
        // session in this plan, so it can't move one.
        var orphan = false
        if let planned = record.plannedSessionID, !snapshot.block.sessions.contains(where: { $0.id == planned }) {
            record.plannedSessionID = nil
            orphan = true
        }
        var adjustment: PlanAdjustment?
        if var earlier = snapshot.sessions.first(where: { $0.id == record.id })?.adjustment, earlier.kind != .asPlanned {
            earlier.rating = record.rating ?? earlier.rating
            adjustment = earlier
        } else if orphan {
            // Pain still makes the coming week easy, whichever plan the session came from.
            let eased = TrainingRules.easeAfterPain(&snapshot.block, after: record)
            adjustment = eased.first.map {
                PlanAdjustment(kind: .easyWeek(sessions: eased.count, lighterAfter: false), sessionID: $0.id, sessionDate: $0.date, rating: record.rating)
            }
        } else {
            (snapshot.block, adjustment) = TrainingRules.adjust(snapshot.block, after: record)
        }
        snapshot.history = [CompletedSession(record: record, adjustment: adjustment)] + snapshot.sessions.filter { $0.id != record.id }
        // "As planned" changes nothing, so it doesn't hide a change still to come.
        if let adjustment, adjustment.kind != .asPlanned { snapshot.lastAdjustment = adjustment }
        lastEdit = nil
        return save(snapshot, immediately: true)
    }

    /// Changes a planned session, for example the test a fitness-test session uses.
    func updateSession(_ id: UUID, _ change: (inout PlannedSession) -> Void) {
        guard var snapshot else { return }
        snapshot.block.mutateSession(id, change)
        snapshot.block.revision += 1
        lastEdit = nil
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
        lastEdit = nil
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
        if let snapshot {
            carried = Kept(
                history: snapshot.sessions, fitness: snapshot.fitnessHistory ?? [], workouts: snapshot.library,
                account: snapshot.account, easyOnlyUntil: snapshot.block.easyOnlyUntil
            )
        }
        // On disk before the plan's own file goes.
        if !carried.isEmpty { carriedFile.saveNow(carried) }
        snapshot = nil
        lastEdit = nil
        file.remove()
        onChange?(nil, .local)
    }

    /// Removes everything this iPhone holds: the plan, history, fitness and built workouts. Used
    /// when the athlete deletes their data, after the account's copy is gone, so nothing is sent.
    func eraseAll() {
        snapshot = nil
        lastEdit = nil
        carried = Kept()
        undoneEdits = []
        isUnreadable = false
        file.remove()
        carriedFile.remove()
        // And any plan file set aside because it couldn't be read.
        let folder = file.url.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for copy in files where copy.lastPathComponent.hasPrefix(Self.unreadablePrefix) {
            try? FileManager.default.removeItem(at: copy)
        }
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

    /// Adds what another device recorded: finished sessions and fitness, by ID. Nothing local is
    /// lost; a session's note arrives if this iPhone had none. Planned sessions finished elsewhere
    /// are marked done here. Doesn't echo back to the account.
    func mergeFromAccount(history remoteHistory: [CompletedSession] = [], fitness remoteFitness: [FitnessEstimate] = []) {
        guard var merged = snapshot else {
            // No plan yet: keep them for the plan onboarding makes.
            carried.history = Self.union(carried.history, remoteHistory)
            carried.fitness = Self.union(carried.fitness, remoteFitness)
            carriedFile.save(carried)
            return
        }
        if !remoteHistory.isEmpty { merged.history = Self.union(merged.sessions, remoteHistory) }
        if !remoteFitness.isEmpty { merged.fitnessHistory = Self.union(merged.fitnessHistory ?? [], remoteFitness) }
        merged.block = merged.block.completing(Set(merged.sessions.compactMap(\.record.plannedSessionID)))
        guard merged != snapshot else { return }
        save(merged, origin: .remote)
    }

    /// Brings the built workouts in line with the account's. A workout deleted on either side
    /// stays deleted, and one added on either side is kept (`AccountMerge.library`).
    ///
    /// - Parameters:
    ///   - confirmed: The workouts the server is known to hold: not this iPhone's own writes that
    ///     are still waiting to be sent.
    ///   - isComplete: The list came from the server, not the offline cache.
    func mergeFromAccount(workouts remote: [CustomWorkout], confirmed: Set<UUID>, isComplete: Bool, uid: String) {
        let account = (snapshot?.account ?? carried.account).flatMap { $0.uid == uid ? $0 : nil }
        let known = Set(account?.workouts ?? [])
        let library = AccountMerge.library(local: snapshot?.library ?? carried.workouts, account: remote, known: known, isComplete: isComplete)
        var copy = account ?? AccountCopy(uid: uid)
        copy.workouts = (isComplete ? confirmed : known.union(confirmed)).sorted { $0.uuidString < $1.uuidString }
        guard var merged = snapshot else {
            carried.workouts = library
            carried.account = copy
            carriedFile.save(carried)
            return
        }
        merged.workouts = library.isEmpty ? nil : library
        merged.account = copy
        guard merged != snapshot else { return }
        save(merged, origin: .remote)
    }

    /// Marks planned sessions done that were finished on the glasses, on this iPhone or another.
    /// The plan itself hasn't changed: every device works this out from the same finished
    /// workouts, so the revision stays and nothing is sent.
    func markDone(_ ids: Set<UUID>) {
        guard var marked = snapshot else { return }
        marked.block = marked.block.completing(ids)
        guard marked != snapshot else { return }
        save(marked, origin: .remote)
    }

    /// Takes the account's plan in place of this iPhone's: another device changed it. History
    /// stays the union of both, and a session done here stays done.
    func adoptFromAccount(_ remote: PlanSync.RemotePlan, uid: String) {
        let remote = remote.reanchored(to: .current)
        var adopted = Snapshot(profile: remote.profile, block: remote.block, notes: remote.notes, authorship: remote.authorship)
        let history = snapshot?.sessions ?? carried.history
        let fitness = snapshot?.fitnessHistory ?? carried.fitness
        let workouts = snapshot?.library ?? carried.workouts
        adopted.history = history.isEmpty ? nil : history
        adopted.fitnessHistory = fitness.isEmpty ? nil : fitness
        adopted.workouts = workouts.isEmpty ? nil : workouts
        adopted.lastAdjustment = remote.lastAdjustment
        adopted.timeZone = remote.timeZone
        adopted.account = accountCopy(uid: uid, blockID: remote.block.id)
        var done = Set(history.compactMap(\.record.plannedSessionID))
        if let local = snapshot?.block, local.id == remote.block.id { done.formUnion(local.completedIDs) }
        adopted.block = adopted.block.completing(done)
        lastEdit = nil
        save(adopted, origin: .remote)
    }

    /// Records that the account has confirmed this iPhone's block.
    func markSynced(blockID: UUID, uid: String) {
        guard var marked = snapshot, marked.block.id == blockID else { return }
        marked.account = accountCopy(uid: uid, blockID: blockID)
        guard marked != snapshot else { return }
        save(marked, origin: .remote)
    }

    /// Forgets what the account held, because it's being emptied. Otherwise workouts that are gone
    /// from it would read as deleted by the athlete, and go from this iPhone too.
    func forgetAccount() {
        carried.account = nil
        guard var forgetting = snapshot, forgetting.account != nil else { return }
        forgetting.account = nil
        save(forgetting, origin: .remote)
    }

    private func accountCopy(uid: String, blockID: UUID) -> AccountCopy {
        let known = snapshot?.account ?? carried.account
        return AccountCopy(uid: uid, blockID: blockID, workouts: known?.uid == uid ? known?.workouts ?? [] : [])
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

    /// Counts changes to the plan. Set by the app environment.
    @ObservationIgnored var track: (AnalyticsEvent) -> Void = { _ in }

    private static let unreadablePrefix = "training-unreadable-"

    private enum Loaded {
        case loaded(Snapshot)
        case missing
        /// Damaged, or written by a newer Kesta: what could still be read. Without a plan, what
        /// belongs to the athlete is kept for the next one, or for the one the account restores.
        case salvaged(Snapshot?, Kept)
        /// The file is there but locked by data protection.
        case unreadable
    }

    private static func load(from url: URL, logger: Logger) -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) { return .loaded(snapshot) }
        // One value that can't be read must never cost the athlete the rest. The file as it was
        // is set aside first, so nothing is thrown away for good.
        let salvaged = SalvagedTraining(data)
        let aside = url.deletingLastPathComponent().appending(path: "\(unreadablePrefix)\(Int(Date.now.timeIntervalSince1970)).json")
        do {
            if salvaged.snapshot == nil {
                try FileManager.default.moveItem(at: url, to: aside)
            } else {
                try FileManager.default.copyItem(at: url, to: aside)
            }
        } catch {
            logger.error("Couldn't set a damaged plan file aside: \(String(describing: type(of: error)), privacy: .public)")
        }
        logger.error("The plan file couldn't be read whole: plan kept \(salvaged.snapshot != nil, privacy: .public), \(salvaged.skipped, privacy: .public) parts lost")
        return .salvaged(salvaged.snapshot, salvaged.snapshot == nil ? salvaged.kept : Kept())
    }

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kesta/training.json")
    }
}

/// A finished session with what followed from it.
nonisolated struct CompletedSession: Codable, Equatable, Identifiable, Sendable {
    var record: SessionRecord
    var adjustment: PlanAdjustment?
    var note: String?
    var noteSource: CoachSource?

    var id: UUID { record.id }
}

/// Who shaped a plan, and why, so the app can say so (ios/AGENTS.md, AI calls).
nonisolated struct PlanAuthorship: Codable, Equatable, Sendable {
    var source: CoachSource
    var reason: String
    /// The coach's choices, reused when the plan is rebuilt. `nil` when the rules planned alone.
    var guidance: PlanGuidance?
    var promptVersion: Int
}

nonisolated extension TrainingStore.Snapshot {
    /// The same plan with its days in another time zone (`PlanTimeZone`).
    func reanchored(to new: TimeZone) -> Self {
        let old = timeZone.flatMap(TimeZone.init(identifier:))
        var moved = self
        moved.block = block.reanchored(from: old, to: new)
        moved.profile = profile.reanchored(from: old, to: new)
        moved.lastAdjustment = lastAdjustment?.reanchored(from: old, to: new)
        moved.timeZone = new.identifier
        return moved
    }

    /// Whether everything the account keeps with the plan is the same, revision aside.
    func hasSamePlan(as other: Self) -> Bool {
        var block = block
        block.revision = other.block.revision
        return block == other.block && profile == other.profile && notes == other.notes
            && authorship == other.authorship && lastAdjustment == other.lastAdjustment
    }
}

/// What can still be read of a plan file that no longer reads whole, value by value.
nonisolated struct SalvagedTraining {
    nonisolated private struct Parts: Decodable {
        var profile: Lossy<AthleteProfile>?
        var block: Lossy<TrainingBlock>?
        var notes: LossyList<PlanNote>?
        var authorship: Lossy<PlanAuthorship>?
        var history: LossyList<CompletedSession>?
        var lastAdjustment: Lossy<PlanAdjustment>?
        var fitnessHistory: LossyList<FitnessEstimate>?
        /// What `Kept` calls the same list.
        var fitness: LossyList<FitnessEstimate>?
        var workouts: LossyList<CustomWorkout>?
        var account: Lossy<TrainingStore.AccountCopy>?
        var easyOnlyUntil: Lossy<Date>?
        var timeZone: Lossy<String>?
    }

    private(set) var snapshot: TrainingStore.Snapshot?
    private(set) var kept = TrainingStore.Kept()
    /// How many finished sessions, estimates and workouts couldn't be read.
    private(set) var skipped = 0

    init(_ data: Data) {
        guard let parts = try? JSONDecoder().decode(Parts.self, from: data) else { return }
        let fitness = parts.fitnessHistory ?? parts.fitness
        kept.history = parts.history?.elements ?? []
        kept.fitness = fitness?.elements ?? []
        kept.workouts = parts.workouts?.elements ?? []
        kept.account = parts.account?.value
        kept.easyOnlyUntil = parts.easyOnlyUntil?.value
        skipped = (parts.history?.skipped ?? 0) + (fitness?.skipped ?? 0) + (parts.workouts?.skipped ?? 0)
        guard let profile = parts.profile?.value, let block = parts.block?.value else { return }
        var snapshot = TrainingStore.Snapshot(profile: profile, block: block, notes: parts.notes?.elements ?? [], authorship: parts.authorship?.value)
        snapshot.history = kept.history.isEmpty ? nil : kept.history
        snapshot.lastAdjustment = parts.lastAdjustment?.value
        snapshot.fitnessHistory = kept.fitness.isEmpty ? nil : kept.fitness
        snapshot.workouts = kept.workouts.isEmpty ? nil : kept.workouts
        snapshot.account = kept.account
        snapshot.timeZone = parts.timeZone?.value
        self.snapshot = snapshot
    }

    /// The file of what a plan left for the next one, whole or in part.
    static func kept(from data: Data) -> TrainingStore.Kept {
        (try? JSONDecoder().decode(TrainingStore.Kept.self, from: data)) ?? SalvagedTraining(data).kept
    }
}
