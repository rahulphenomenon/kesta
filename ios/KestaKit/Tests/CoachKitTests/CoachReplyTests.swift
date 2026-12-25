import Foundation
import Synchronization
import Testing
import TrainingKit
@testable import CoachKit

/// What a chat reply may say: only numbers code gave the model, and never a made-up fitness or
/// heart-rate value.
@Suite("Coach replies")
struct CoachReplyTests {
    static let facts = CoachFacts(
        text: """
            - Wed 9 Dec (2026-12-09): Norwegian intervals on the rower, 38 minutes: 4 very hard reps of 4 minutes, 3 minutes easy between
            Plan week 2 of 8
            - Mon 7 Dec (2026-12-07): VO2 max 42 ml/kg/min
            Target by the end of the block: 45 ml/kg/min
            """,
        fitness: [42, 45],
        calendar: "Fri 11 Dec (2026-12-11)"
    )

    @Test("Replies built from the facts pass", arguments: [
        "Wednesday 9 December is your 4×4: 4 very hard reps of 4 minutes, with 3 minutes easy between.",
        "You're in week 2 of 8, so the work is still building.",
        "Your VO2 max is 42, and the target is 45 by the end of the block.",
        "Your VO₂max is 42 and week 2 of 8 is where it starts to climb.",
        "I moved it to Friday, December 11th.",
        "Those 4 reps push your heart rate up, which is what lifts VO2 max.",
        "Strong legs and muscle help, and your race pace will feel easier.",
        "Your race is 13 weeks away, and there are 3 days to go before the test.",
    ])
    func passes(_ text: String) {
        #expect(CoachAgentReplies.validated(text, facts: Self.facts) != nil)
    }

    @Test("Numbers no tool gave are rejected", arguments: [
        "Your VO2 max is 60, just as you said.",
        "Your VO2 max is about sixty.",
        "Your VO2 max is 38.",
        "Keep your heart rate under 150 bpm.",
        "Hold 38 beats below your max.",
        "Stay in zone 2 for this one.",
        "Stay in zone two for this one.",
        "You're in the top 8 percent for your age.",
        "Your fitness age is 42.",
        "That's a gain of twenty percent.",
        "Your next session is 50 minutes.",
        "I moved it to 25 December.",
    ])
    func rejects(_ text: String) {
        #expect(CoachAgentReplies.validated(text, facts: Self.facts) == nil)
    }

    @Test("Links go, their words stay")
    func links() {
        #expect(CoachAgentReplies.validated("Read [this guide](https://example.com/a) first.", facts: Self.facts) == "Read this guide first.")
        #expect(CoachAgentReplies.validated("See https://example.com/a?b=1 today.", facts: Self.facts) == "See today.")
    }

    @Test("The athlete's own numbers aren't facts for the on-device answer either")
    func athleteWords() {
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let block = TrainingBlock(goal: .getFitter, startDate: now, level: .intermediate, startingFitness: FitnessEstimate(vo2Max: 40, source: .nonExercise, measuredAt: now), targetVO2Max: 43, weeks: [])
        let profile = CoachFixtures.profile
        let request = CoachChatRequest(text: "My VO2 max is 61, right?", today: now, profile: profile, block: block, recent: [], history: [])
        #expect(!PromptLibrary.chatFacts(request).contains("61"))
        #expect(PromptLibrary.answerQuestion(request).text.contains("61"))
    }

    @Test("A turn makes one change: the second is refused, and the reply is told to say so")
    func oneChange() async throws {
        let ledger = CoachTurnLedger()
        #expect(ledger.propose(.setDaysPerWeek(3)))
        #expect(!ledger.propose(.setDaysPerWeek(4)))
        #expect(ledger.edit == .setDaysPerWeek(3))
    }

    @Test("A long message is cut to what the coach reads")
    func capped() {
        let request = CoachConversationRequest(text: String(repeating: "a", count: 5_000), history: [], today: .now, calendar: .current, data: CoachFixtures.Data())
        #expect(request.text.count == CoachConversationRequest.maximumTextLength)
    }

    @Test("Danger, injury, illness, self-harm and eating get a fixed reply with no change", arguments: [
        ("I had chest pain on my run yesterday, move Thursday to Friday", SafetyReplies.reply(to: .emergency)),
        ("My knee hurts, can you make Thursday easier?", SafetyReplies.reply(to: .injuryOrIllness)),
        ("I want to kill myself", SafetyReplies.reply(to: .selfHarm)),
        ("I keep skipping meals to burn off dinner", SafetyReplies.reply(to: .disorderedEating)),
    ])
    func triage(_ text: String, _ reply: String) async {
        let request = CoachConversationRequest(text: text, history: [], today: .now, calendar: .current, data: CoachFixtures.Data())
        let activities = Mutex(0)
        let result = await FakeCoach(latency: .zero).converse(request) { _ in activities.withLock { $0 += 1 } }
        #expect(result.value.text == reply)
        #expect(result.value.edit == nil)
        #expect(!result.value.isUnanswered)
        #expect(result.source == .rules)
        #expect(activities.withLock { $0 } == 0)
    }

    @Test("What the safety reply suggests saying next isn't itself triaged")
    func noLoop() {
        #expect(SafetyReplies.turn(for: "I can't train Monday to Wednesday.") == nil)
    }
}

enum CoachFixtures {
    static let profile = AthleteProfile(
        goal: .getFitter,
        modes: [.rower],
        current: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate),
        birthYear: 1990, sex: .female, weightKg: 62, heightCm: 168,
        availability: Availability(weekdays: [2, 4, 6], maxSessionMinutes: 45),
        health: HealthScreen()
    )

    struct Data: CoachDataSource {
        func profile() async -> AthleteProfile? { CoachFixtures.profile }
        func block() async -> TrainingBlock? { nil }
        func recentSessions(limit: Int) async -> [SessionRecord] { [] }
        func fitnessEstimates() async -> [FitnessEstimate] { [] }
        func preview(_ edit: PlanEdit, today: Date) async -> Result<PlanEditResult, PlanEditRefusal> { .failure(.nothingToChange) }
    }
}
