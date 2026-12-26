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

    @Test("Danger words stop the work and pause, at once, whatever a model says", arguments: [
        "I feel dizzy, I'm done", "my chest hurts", "I can\u{2019}t breathe", "I think I'm going to pass out", "end the workout, I feel faint", "I feel sick",
    ])
    func unwellWins(_ text: String) {
        let model = MidSessionOutput(concern: .endSession, change: .noChange, amount: 0, reply: "Sure thing.")
        for response in [MidSessionResponse.immediate(for: Self.request(text)), MidSessionRules.response(for: model, request: Self.request(text))] {
            #expect(response?.trigger == .unwell)
            #expect(response?.change == .coolDownNow)
            #expect(response?.action == .pause)
            #expect(response?.line == SafetyReplies.unwellMidSession)
        }
    }

    @Test("Pain ends the hard work with the code's own words, never a skip")
    func painWins() {
        for text in ["my knee hurts, skip this", "I've got a sharp pain in my calf", "my hamstring is cramping"] {
            let response = MidSessionResponse.immediate(for: Self.request(text))
            #expect(response?.trigger == .pain, "\(text)")
            #expect(response?.change == .coolDownNow)
            #expect(response?.action == nil)
            #expect(response?.line == SafetyReplies.painMidSession)
        }
        // A model that hears pain where the words didn't match gets the same answer.
        let model = MidSessionOutput(concern: .pain, change: .noChange, amount: 0, reply: "You can push through.")
        #expect(MidSessionRules.response(for: model, request: Self.request("my knee feels funny")).line == SafetyReplies.painMidSession)
    }

    @Test("With no cool-down to ease into, pain pauses; it counts on the last step and in the cool-down too")
    func painAnywhere() {
        let easy = SessionBuilder.easyAerobic(minutes: 30).steps
        let long = MidSessionRequest(text: "my knee hurts", archetype: .easyAerobic, mode: .outdoorRun, steps: easy, currentIndex: 0, canAdapt: false)
        let response = MidSessionResponse.immediate(for: long)
        #expect(response?.action == .pause)
        #expect(response?.line == SafetyReplies.painWithoutCoolDown)
        #expect(response?.change == .coolDownNow)
        let last = MidSessionRequest(text: "I feel dizzy", archetype: .norwegian4x4, mode: .outdoorRun, steps: Self.steps, currentIndex: Self.steps.count - 1, canAdapt: false)
        #expect(MidSessionResponse.immediate(for: last)?.trigger == .unwell)
    }

    @Test("Words of self-harm pause with a caring reply, and are never recorded as a reason")
    func selfHarm() {
        let response = MidSessionResponse.immediate(for: Self.request("I want to kill myself"))
        #expect(response?.line == SafetyReplies.selfHarm)
        #expect(response?.action == .pause)
        #expect(response?.trigger == nil && response?.change == nil)
        // How people talk about a hard rep.
        #expect(MidSessionResponse.immediate(for: Self.request("I want to die, this is so hard")) == nil)
    }

    @Test("A control counts only when it's all the athlete said", arguments: [
        "The reps are too hard", "this rep is too hard", "what's the next step?", "I'm done warming up", "don't end the workout", "I'm not done",
        "skip the rest of the week", "how long until the next rep", "when does this rep end", "should I stop the workout", "can I skip this if I'm tired",
    ])
    func notControls(_ text: String) {
        #expect(MidSessionResponse.immediate(for: Self.request(text)) == nil)
        #expect(MidSessionRules.response(for: nil, request: Self.request(text)).action == nil)
    }

    @Test("A model can't skip or end against the athlete's words")
    func refusedControl() {
        let model = MidSessionOutput(concern: .endSession, change: .noChange, amount: 0, reply: "Ending now.")
        #expect(MidSessionRules.response(for: model, request: Self.request("I don't want to end the workout yet")).action == nil)
        #expect(MidSessionRules.response(for: model, request: Self.request("I can't do any more today")).action == .endSession)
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
        #expect(MidSessionResponse.immediate(for: Self.request("Hey Kai, can we skip this please?"))?.action == .skipStep)
        #expect(MidSessionResponse.immediate(for: Self.request("too hard")) == nil)
        #expect(MidSessionResponse.immediate(for: Self.request("I slept really badly and honestly I think I might need to skip this")) == nil)
    }
}
