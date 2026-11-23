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
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kesta/training.json")
    }
}

/// Who shaped a plan, and why, so the app can say so (ios/AGENTS.md, AI calls).
struct PlanAuthorship: Codable, Equatable, Sendable {
    var source: CoachSource
    var reason: String
    /// The coach's choices, reused when the plan is rebuilt. `nil` when the rules planned alone.
    var guidance: PlanGuidance?
    var promptVersion: Int
}
