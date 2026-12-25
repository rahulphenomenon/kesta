import CoachKit
import Foundation
import os
import TrainingKit

// The Coach tab's one endless conversation, kept on this iPhone as a small JSON file in
// Application Support so it survives relaunch. Long-term facts (profile, plan, history,
// fitness) are never stored here: the coach reads them fresh from the training store on every
// turn, through `TrainingStoreCoachData`. The stored types aren't tied to the main actor, so the
// file is written off it.

/// One message in the thread.
nonisolated struct CoachMessage: Identifiable, Codable, Equatable, Sendable {
    nonisolated enum Speaker: String, Codable, Sendable {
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
    /// Whether no model could answer, so Try again is offered. `nil` in threads saved before this
    /// was kept, where an answer from the rules meant the same.
    var isUnanswered: Bool?
}

/// A plan change in the thread: the edit, how it read when proposed, and what the athlete did.
nonisolated struct CoachProposal: Codable, Equatable, Sendable {
    nonisolated enum State: Codable, Equatable, Sendable {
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
    /// The edit in the training store this became, so Undo here only ever undoes this change.
    var editID: UUID?
}

/// One changed session, before and after. A stored copy of TrainingKit's `PlanChange`.
nonisolated struct ChangeLine: Codable, Equatable, Sendable {
    nonisolated enum Kind: String, Codable, Sendable {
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
    enum Loaded {
        case messages([CoachMessage])
        /// The file is there but can't be opened yet: the phone hasn't been unlocked since it
        /// started.
        case locked
    }

    private let file: StoredFile<[CoachMessage]>?
    private let logger = Logger(subsystem: "app.kesta", category: "CoachThread")

    init(fileURL: URL? = CoachThread.defaultURL) {
        file = fileURL.map { StoredFile(url: $0) }
    }

    /// The saved thread. Messages that can't be read are left out, and the file they were in is
    /// set aside rather than overwritten.
    func load() -> Loaded {
        guard let fileURL = file?.url, FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return .messages([]) }
        guard let data = try? Data(contentsOf: fileURL) else { return .locked }
        if let messages = try? JSONDecoder().decode([CoachMessage].self, from: data) { return .messages(messages) }
        let readable = (try? JSONDecoder().decode(LossyList<CoachMessage>.self, from: data))?.elements ?? []
        let aside = fileURL.deletingLastPathComponent().appending(path: "\(Self.unreadablePrefix)\(Int(Date.now.timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: fileURL, to: aside)
        logger.error("Part of the coach thread couldn't be read; the file was set aside")
        save(readable)
        return .messages(readable)
    }

    /// Saves the thread soon, off the main actor. The latest call wins.
    func save(_ messages: [CoachMessage]) { file?.save(messages) }

    /// Finishes any write still waiting, so none lands after this returns.
    func flush() { file?.flush() }

    /// The end of the last finished session Kai has mentioned, so receipts never repeat.
    /// Kept apart from the messages, so clearing the conversation doesn't bring old ones back.
    var receiptsThrough: Date? {
        get {
            guard file != nil else { return nil }
            return UserDefaults.standard.object(forKey: Self.receiptsKey) as? Date
        }
        nonmutating set {
            guard file != nil else { return }
            UserDefaults.standard.set(newValue, forKey: Self.receiptsKey)
        }
    }

    /// Removes the saved thread, and any write of it still waiting.
    func erase() { file?.remove() }

    /// Removes everything the Coach tab keeps on this iPhone: the thread, copies set aside
    /// because they couldn't be read, and how far receipts got. Call `CoachModel.shutDown()`
    /// first, so nothing is written afterwards.
    static func eraseAll(fileURL: URL = CoachThread.defaultURL) {
        let manager = FileManager.default
        try? manager.removeItem(at: fileURL)
        let files = (try? manager.contentsOfDirectory(at: fileURL.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(unreadablePrefix) {
            try? manager.removeItem(at: file)
        }
        UserDefaults.standard.removeObject(forKey: receiptsKey)
    }

    private static let receiptsKey = "coach.receiptsThrough"
    private static let unreadablePrefix = "coach-thread-unreadable-"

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
