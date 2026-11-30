import Testing
import TrainingKit
@testable import CoachKit

/// The rules around what the athlete says mid-session: controls by voice, and how far a change
/// may go whatever the model asks for.
@Suite("Mid-session rules")
struct MidSessionRulesTests {
    static let steps = SessionBuilder.norwegian4x4(reps: 4).steps
    static var firstRep: Int { steps.firstIndex { $0.role == .work }! }

    static func request(_ text: String) -> MidSessionRequest {
        MidSessionRequest(text: text, archetype: .norwegian4x4, mode: .rower, steps: steps, currentIndex: firstRep, canAdapt: true)
    }

    @Test("Asking to skip or end becomes that control, even without the model", arguments: [
        ("skip this rep", SessionAction.skipStep),
        ("let's move on", .skipStep),
        ("I'm done for today", .endSession),
        ("end the workout", .endSession),
        ("I\u{2019}m done with this rep", .skipStep),
    ])
    func controls(_ text: String, _ action: SessionAction) {
        let response = MidSessionRules.response(for: nil, request: Self.request(text))
        #expect(response.action == action)
        #expect(response.change == nil)
    }

    @Test("Sounding unwell is never treated as a control")
    func unwellWins() {
        let output = MidSessionOutput(concern: .endSession, change: .noChange, amount: 0, reply: "Sure thing.")
        let response = MidSessionRules.response(for: output, request: Self.request("I feel dizzy, I'm done"))
        #expect(response.action == nil)
        #expect(response.trigger == .unwell)
    }

    @Test("Change sizes stay inside the rules' limits")
    func clamped() {
        let request = Self.request("too hard")
        #expect(MidSessionRules.sized(.shortenReps(percent: 25), amount: 80, request: request) == .shortenReps(percent: 40))
        #expect(MidSessionRules.sized(.shortenReps(percent: 25), amount: 5, request: request) == .shortenReps(percent: 15))
        #expect(MidSessionRules.sized(.extendRecovery(seconds: 60), amount: 200, request: request) == .extendRecovery(seconds: 90))
        #expect(MidSessionRules.sized(.extendRecovery(seconds: 60), amount: 0, request: request) == .extendRecovery(seconds: 60))
        // Three reps are left after the first: at most two can go, so one always stays.
        #expect(MidSessionRules.sized(.dropReps(count: 1), amount: 9, request: request) == .dropReps(count: 2))
    }

    @Test("Short, clear controls are answered at once; anything else waits for the coach")
    func immediate() {
        #expect(MidSessionResponse.immediate(for: Self.request("skip this one"))?.action == .skipStep)
        #expect(MidSessionResponse.immediate(for: Self.request("I\u{2019}m done, end the workout"))?.action == .endSession)
        #expect(MidSessionResponse.immediate(for: Self.request("my knee hurts, skip this")) == nil)
        #expect(MidSessionResponse.immediate(for: Self.request("I feel dizzy, I'm done")) == nil)
        #expect(MidSessionResponse.immediate(for: Self.request("too hard")) == nil)
        #expect(MidSessionResponse.immediate(for: Self.request("I slept really badly and honestly I think I might need to skip this")) == nil)
    }
}
