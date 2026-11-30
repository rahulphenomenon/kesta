import CoachKit
import Foundation
import os
import TrainingKit

// The Coach tab's one endless conversation, kept on this iPhone as a small JSON file in
// Application Support so it survives relaunch. Long-term facts (profile, plan, history,
// fitness) are never stored here: the coach reads them fresh from the training store on every
// turn, through `TrainingStoreCoachData`.

/// One message in the thread.
struct CoachMessage: Identifiable, Codable, Equatable {
    enum Speaker: String, Codable {
        case athlete
        case coach
    }

    var id = UUID()
    var speaker: Speaker
    var text: String
    var date: Date
    /// Which path wrote a coach message. `nil` for the athlete's own words.
    var source: CoachSource?
    /// A plan change the coach proposed with this message, which the rules accepted.
    var proposal: CoachProposal?
    /// Shows the athlete's current plan as a card under the message.
    var showsPlan: Bool?
    /// The finished session this message is a receipt for, drawn as its shape under the text.
    var receiptFor: UUID?
}

/// A plan change in the thread: the edit, how it read when proposed, and what the athlete did.
struct CoachProposal: Codable, Equatable {
    enum State: Codable, Equatable {
        case pending
        case applied
        case dismissed
        /// The plan moved on since the change was proposed and the rules no longer accept it.
        case expired(reason: String)
    }

    var edit: PlanEdit
    var title: String
    /// The sessions the change touched when it was proposed, so the card still reads right
    /// after it's applied or the app relaunches.
    var changes: [ChangeLine]
    var state: State = .pending
}

/// One changed session, before and after. A stored copy of TrainingKit's `PlanChange`.
struct ChangeLine: Codable, Equatable {
    enum Kind: String, Codable {
        case added
        case removed
        case changed
    }

    var kind: Kind
    var date: Date
    var before: PlannedSession?
    var after: PlannedSession?

    init(_ change: PlanChange) {
        switch change.kind {
        case .added: kind = .added
        case .removed: kind = .removed
        case .changed: kind = .changed
        }
        date = change.date
        before = change.before
        after = change.after
    }
}

/// Reads and writes the thread. Pass `nil` for a thread that lives only in memory (previews).
struct CoachThread {
    let fileURL: URL?
    private let logger = Logger(subsystem: "app.kesta", category: "CoachThread")

    init(fileURL: URL? = CoachThread.defaultURL) {
        self.fileURL = fileURL
    }

    func load() -> [CoachMessage] {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            return try JSONDecoder().decode([CoachMessage].self, from: data)
        } catch {
            // A thread that can't be read starts fresh; nothing in it is needed to train.
            logger.error("The coach thread couldn't be read and starts fresh")
            return []
        }
    }

    func save(_ messages: [CoachMessage]) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(messages)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            logger.error("Couldn't save the coach thread: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// The end of the last finished session Kai has mentioned, so receipts never repeat.
    /// Kept apart from the messages, so clearing the conversation doesn't bring old ones back.
    var receiptsThrough: Date? {
        get {
            guard fileURL != nil else { return nil }
            return UserDefaults.standard.object(forKey: Self.receiptsKey) as? Date
        }
        nonmutating set {
            guard fileURL != nil else { return }
            UserDefaults.standard.set(newValue, forKey: Self.receiptsKey)
        }
    }

    private static let receiptsKey = "coach.receiptsThrough"

    func erase() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    nonisolated static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kesta/coach-thread.json")
    }
}

/// What the coach may read and propose, over the training store. The store lives on the main
/// actor; the coach may call from anywhere, so every read hops there.
nonisolated struct TrainingStoreCoachData: CoachDataSource {
    let store: TrainingStore

    func profile() async -> AthleteProfile? {
        await MainActor.run { store.snapshot?.profile }
    }

    func block() async -> TrainingBlock? {
        await MainActor.run { store.snapshot?.block }
    }

    func recentSessions(limit: Int) async -> [SessionRecord] {
        await MainActor.run { Array((store.snapshot?.sessions ?? []).prefix(limit).map(\.record)) }
    }

    func fitnessEstimates() async -> [FitnessEstimate] {
        await MainActor.run {
            guard let snapshot = store.snapshot else { return [] }
            return snapshot.fitnessHistory ?? [snapshot.block.startingFitness]
        }
    }

    func preview(_ edit: PlanEdit, today: Date) async -> Result<PlanEditResult, PlanEditRefusal> {
        await MainActor.run { store.preview(edit, today: today) }
    }
}
