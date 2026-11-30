import CoachKit
import Foundation
import Observation
import SwiftUI
import TrainingKit

/// The Coach tab: one endless conversation with a coach that reads the athlete's training
/// through `TrainingStoreCoachData` and proposes plan changes the rules have already checked.
@MainActor
@Observable
final class CoachModel {
    private(set) var messages: [CoachMessage]
    var draft = ""
    /// What the coach is doing right now, while it works. `nil` before its first step.
    private(set) var activity: CoachActivity?
    private(set) var isWorking = false
    /// The message whose change was applied last, the one Undo puts back.
    private(set) var lastAppliedID: UUID?

    // Haptic triggers.
    private(set) var sentCount = 0
    private(set) var replyCount = 0
    private(set) var appliedCount = 0

    @ObservationIgnored let coach: any Coach
    @ObservationIgnored let store: TrainingStore
    @ObservationIgnored private let thread: CoachThread
    @ObservationIgnored private var calendar: Calendar

    init(coach: any Coach, store: TrainingStore, thread: CoachThread = CoachThread(), calendar: Calendar = .current) {
        self.coach = coach
        self.store = store
        self.thread = thread
        self.calendar = calendar
        self.messages = thread.load()
    }

    var canSend: Bool {
        !isWorking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The thread split by day, oldest first.
    var days: [CoachDay] {
        var days: [CoachDay] = []
        for message in messages {
            let day = calendar.startOfDay(for: message.date)
            if days.last?.day == day {
                days[days.count - 1].messages.append(message)
            } else {
                days.append(CoachDay(day: day, messages: [message]))
            }
        }
        return days
    }

    /// The last coach message, when no model could answer it, so it can be asked again.
    var retryableID: UUID? {
        guard !isWorking, let last = messages.last, last.speaker == .coach, last.source == .rules, last.proposal == nil,
              messages.dropLast().last?.speaker == .athlete else { return nil }
        return last.id
    }

    func prewarm() {
        Task { await coach.prewarm() }
    }

    /// Sends the draft, or `text` (a suggestion) when given.
    func send(_ text: String? = nil) {
        let words = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isWorking, !words.isEmpty else { return }
        if text == nil { draft = "" }
        let history = messages.map(\.chatTurn)
        messages.append(CoachMessage(speaker: .athlete, text: words, date: .now))
        sentCount += 1
        save()
        ask(words, history: history)
    }

    /// Asks again after an answer no model could give.
    func retry() {
        guard let id = retryableID, let index = messages.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let question = messages[index - 1].text
        messages.remove(at: index)
        let history = messages.dropLast().map(\.chatTurn)
        save()
        ask(question, history: Array(history))
    }

    private func ask(_ text: String, history: [CoachChatTurn]) {
        isWorking = true
        activity = nil
        let (stream, continuation) = AsyncStream.makeStream(of: CoachActivity.self)
        let request = CoachConversationRequest(text: text, history: history, today: .now, calendar: calendar, data: TrainingStoreCoachData(store: store))
        Task {
            // The coach reports what it's doing from wherever it runs; the stream keeps the
            // order and lands each step here.
            let watcher = Task {
                for await step in stream { self.activity = step }
            }
            let result = await coach.converse(request) { continuation.yield($0) }
            continuation.finish()
            await watcher.value
            receive(result)
        }
    }

    private func receive(_ result: CoachResult<CoachTurn>) {
        var reply = CoachMessage(speaker: .coach, text: result.value.text, date: .now, source: result.source)
        if let edit = result.value.edit {
            // The coach proposes only what the rules accept; checking again here shows exactly
            // what changes, from the plan as it is now.
            switch store.preview(edit, today: .now, calendar: calendar) {
            case .success(let preview):
                reply.proposal = CoachProposal(edit: edit, title: edit.title, changes: preview.revision.changes.map(ChangeLine.init))
            case .failure(let refusal):
                reply.text += "\n\n" + String(localized: refusal.message)
            }
        }
        messages.append(reply)
        isWorking = false
        activity = nil
        replyCount += 1
        save()
        AccessibilityNotification.Announcement(String(localized: "Coach: \(reply.text)")).post()
    }

    // MARK: - Plan changes

    func apply(_ id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }), var proposal = messages[index].proposal else { return }
        switch store.preview(proposal.edit, today: .now, calendar: calendar) {
        case .success(let result):
            store.apply(result, title: proposal.title)
            proposal.changes = result.revision.changes.map(ChangeLine.init)
            proposal.state = .applied
            lastAppliedID = id
            appliedCount += 1
        case .failure(let refusal):
            proposal.state = .expired(reason: String(localized: refusal.message))
        }
        messages[index].proposal = proposal
        save()
    }

    func notNow(_ id: UUID) {
        setState(.dismissed, for: id)
    }

    /// Whether Undo can still put this change back: it's the last change made to the plan.
    func canUndo(_ id: UUID) -> Bool {
        lastAppliedID == id && store.lastEdit != nil
    }

    func undo(_ id: UUID) {
        guard canUndo(id) else { return }
        store.undoLastEdit()
        lastAppliedID = nil
        setState(.pending, for: id)
    }

    private func setState(_ state: CoachProposal.State, for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].proposal?.state = state
        save()
    }

    // MARK: - The thread

    func clear() {
        messages = []
        lastAppliedID = nil
        thread.erase()
    }

    private func save() {
        thread.save(messages)
    }

    /// Picks up from onboarding's "Edit plan": Kai shows the plan just made and asks what to
    /// change, so the conversation carries on here.
    func continueFromOnboarding() {
        let now = Date.now
        messages.append(CoachMessage(speaker: .coach, text: String(localized: "Here's the plan we just made."), date: now, showsPlan: true))
        messages.append(CoachMessage(speaker: .coach, text: String(localized: "What would you like to change? Type or tap the mic and tell me."), date: now))
        replyCount += 1
        save()
    }

    #if DEBUG
    /// Previews: a thread already under way.
    func seed(_ messages: [CoachMessage]) {
        self.messages = messages
    }
    #endif
}

/// One day of the thread.
struct CoachDay: Identifiable {
    var day: Date
    var messages: [CoachMessage]
    var id: Date { day }
}

extension CoachMessage {
    var chatTurn: CoachChatTurn {
        CoachChatTurn(speaker: speaker == .athlete ? .athlete : .coach, text: text)
    }
}

extension CoachActivity {
    /// The live status line while the coach works.
    var line: LocalizedStringResource {
        switch self {
        case .readingProfile: "Reading your profile…"
        case .readingPlan: "Reading your plan…"
        case .readingHistory: "Looking through your sessions…"
        case .readingProgress: "Checking how your fitness is trending…"
        case .checkingChange: "Checking the change against your training rules…"
        case .writing: "Writing…"
        }
    }
}
