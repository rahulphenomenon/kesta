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

        var sessions: [CompletedSession] { history ?? [] }

        /// The latest fitness: the newest test, or where the plan started.
        var currentFitness: FitnessEstimate { fitnessHistory?.last ?? block.startingFitness }
    }

    private(set) var snapshot: Snapshot?
    private let fileURL: URL
    private let logger = Logger(subsystem: "app.kesta", category: "TrainingStore")

    var hasPlan: Bool { snapshot != nil }

    init(fileURL: URL = TrainingStore.defaultURL) {
        self.fileURL = fileURL
        snapshot = Self.load(from: fileURL)
    }

    /// Saves a new plan. Returns false if it couldn't be written; the plan stays in memory.
    @discardableResult
    func save(profile: AthleteProfile, result: PlanResult, authorship: PlanAuthorship?) -> Bool {
        save(Snapshot(profile: profile, block: result.block, notes: result.notes, authorship: authorship))
    }

    /// Saves a snapshot as the current plan, replacing any other.
    @discardableResult
    func save(_ snapshot: Snapshot) -> Bool {
        self.snapshot = snapshot
        onChange?(snapshot)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            logger.error("Couldn't save the plan: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    /// Rebuilds the plan from today after a profile change, keeping the starting fitness and the
    /// coach's choices. The rules check those choices again against the new profile.
    func replan(with profile: AthleteProfile, calendar: Calendar = .current) {
        guard let snapshot else { return }
        let result = RuleBasedPlanner(calendar: calendar).makeBlock(
            for: profile,
            fitness: snapshot.block.startingFitness,
            startingOn: .now,
            guidance: snapshot.authorship?.guidance
        )
        save(profile: profile, result: result, authorship: snapshot.authorship)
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
        guard let lastEdit, var restored = snapshot else { return }
        // Sessions finished since the edit stay finished.
        restored.block = lastEdit.before.block
        restored.profile = lastEdit.before.profile
        restored.notes = lastEdit.before.notes
        for done in restored.sessions.compactMap(\.record.plannedSessionID) {
            restored.block.mutateSession(done) { $0.status = .completed }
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
        let (block, adjustment) = TrainingRules.adjust(snapshot.block, after: record)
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
            if !(snapshot.fitnessHistory ?? []).contains(start) {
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

    /// Clears the plan so onboarding runs again.
    func reset() {
        snapshot = nil
        try? FileManager.default.removeItem(at: fileURL)
        onChange?(nil)
    }

    /// Called after every local change, so the plan can be synced. Set by the app environment.
    @ObservationIgnored var onChange: ((Snapshot?) -> Void)?

    private static func load(from url: URL) -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) { return snapshot }
        // History that can't be read must never cost the athlete their plan.
        guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        object["history"] = nil
        object["lastAdjustment"] = nil
        guard let trimmed = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: trimmed)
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
