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
    /// Kai is looking over a session just finished, before saying what it changed.
    private(set) var isAnalyzing = false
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
        !isWorking && !isAnalyzing && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        guard !isWorking, !isAnalyzing, !words.isEmpty else { return }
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
                // The rules accepted it, so it applies at once; the card offers Undo.
                let changes = preview.revision.changes.map(ChangeLine.init)
                let title = KaiLines.changeTitle(changes, fallback: edit.title)
                store.apply(preview, title: title)
                reply.proposal = CoachProposal(edit: edit, title: title, changes: changes, state: .applied)
                reply.text = Self.withoutApplyInvitation(reply.text)
                lastAppliedID = reply.id
                appliedCount += 1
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
        if let proposal = reply.proposal, proposal.state == .applied {
            Task {
                // Kai's confirmation follows a beat after the card, like a second message.
                try? await Task.sleep(for: .milliseconds(700))
                say(KaiLines.applied(proposal.changes))
            }
        }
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
            messages[index].proposal = proposal
            say(KaiLines.applied(proposal.changes))
            return
        case .failure(let refusal):
            proposal.state = .expired(reason: String(localized: refusal.message))
        }
        messages[index].proposal = proposal
        save()
    }

    /// The coach is told the athlete taps Apply, but accepted changes now apply at once: drops
    /// the sentence asking them to, so the words match the card.
    static func withoutApplyInvitation(_ text: String) -> String {
        let pattern = /(?i)(tap|hit|press)\s+apply|apply it|if it looks right|it is not applied|isn't applied yet/
        var kept: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            if sentence.firstMatch(of: pattern) == nil { kept.append(sentence.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        let joined = kept.joined(separator: " ")
        return joined.isEmpty ? text : joined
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
        // Put back, with Apply still there if the athlete changes their mind.
        setState(.dismissed, for: id)
        say(KaiLines.undone)
    }

    /// Adds a line Kai says from code, not from a model.
    private func say(_ text: String, receiptFor: UUID? = nil) {
        messages.append(CoachMessage(speaker: .coach, text: text, date: .now, receiptFor: receiptFor))
        replyCount += 1
        save()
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
        greetIfEmpty()
    }

    // MARK: - Kai's memory

    /// The tab came into view: Kai greets an empty thread, then mentions every session
    /// finished since the last one it mentioned.
    func appeared() {
        greetIfEmpty()
        mentionFinishedSessions()
    }

    /// Kai opens the conversation, so it never starts with the athlete.
    private func greetIfEmpty() {
        guard messages.isEmpty, !isWorking else { return }
        let now = Date.now
        messages = [
            CoachMessage(speaker: .coach, text: String(localized: "Hi, I'm Kai, your coach."), date: now),
            CoachMessage(speaker: .coach, text: String(localized: "I can see your plan, your sessions and your fitness. Ask me about any of it, or tell me what's changed and I'll fit your plan around it."), date: now),
        ]
        save()
    }

    /// A compact receipt for each session finished since the last one mentioned, with what
    /// Kai changed mid-session and why, then, after a moment looking it over, what the session
    /// changed in the plan.
    private func mentionFinishedSessions() {
        guard let snapshot = store.snapshot, !isWorking, !isAnalyzing else { return }
        let finished = snapshot.sessions.sorted { $0.record.endedAt < $1.record.endedAt }
        let fresh: [CompletedSession]
        if let through = thread.receiptsThrough {
            fresh = finished.filter { $0.record.endedAt > through }
        } else {
            // The first time: only a session from the last day, so old history isn't replayed.
            fresh = finished.last.map { $0.record.endedAt > .now.addingTimeInterval(-86_400) ? [$0] : [] } ?? []
        }
        thread.receiptsThrough = max(finished.last?.record.endedAt ?? .distantPast, thread.receiptsThrough ?? .now)
        guard !fresh.isEmpty else { return }
        isAnalyzing = true
        Task {
            for done in fresh {
                messages.append(CoachMessage(speaker: .coach, text: KaiLines.receipt(done, in: snapshot.block), date: .now, receiptFor: done.id))
                if let why = KaiLines.adaptations(done.record) {
                    messages.append(CoachMessage(speaker: .coach, text: why, date: .now))
                }
                replyCount += 1
                save()
                await waitForNote(on: done.id)
                guard let latest = store.snapshot else { break }
                let session = latest.sessions.first { $0.id == done.id } ?? done
                say(KaiLines.afterSession(session, snapshot: latest))
            }
            isAnalyzing = false
        }
    }

    /// Waits while the session's debrief note is still being written, at least long enough
    /// for the analysis to read, and never more than a few seconds.
    private func waitForNote(on id: UUID) async {
        let started = ContinuousClock.now
        while ContinuousClock.now - started < .seconds(8) {
            try? await Task.sleep(for: .milliseconds(300))
            let written = store.snapshot?.sessions.first { $0.id == id }?.note != nil
            if written, ContinuousClock.now - started >= .milliseconds(1600) { return }
        }
    }

    /// Up to three things to ask, from the plan as it is: the next session's real effort,
    /// today's rest, and how the last session felt.
    var suggestions: [String] {
        guard let snapshot = store.snapshot else { return [] }
        let calendar = Calendar.current
        let now = Date.now
        var asks: [String] = []
        if let next = snapshot.block.sessions.first(where: { $0.status == .planned && $0.date >= calendar.startOfDay(for: now) }) {
            if next.benchmark != nil {
                asks.append(String(localized: "What does my test measure?"))
            } else {
                let effort = String(localized: next.structure.peakEffort.name).lowercased()
                asks.append(String(localized: "Why is my next session \(effort)?"))
            }
        }
        let trainsToday = snapshot.block.sessions.contains { calendar.isDate($0.date, inSameDayAs: now) && $0.status == .planned }
        asks.append(trainsToday ? String(localized: "Can I move today's session to tomorrow?") : String(localized: "What should I do on a rest day?"))
        switch snapshot.sessions.first?.record.rating {
        case .hard?, .tooHard?: asks.append(String(localized: "My last session felt too hard"))
        case .easy?: asks.append(String(localized: "My last session felt easy"))
        default: asks.append(String(localized: "How is my fitness trending?"))
        }
        return Array(asks.prefix(3))
    }

    /// Whether to offer the suggestions: after a line Kai wrote itself, with nothing pending.
    var showsSuggestions: Bool {
        guard !isWorking, !isAnalyzing, let last = messages.last, last.speaker == .coach, last.source == nil else { return false }
        return !messages.contains { $0.proposal?.state == .pending }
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
