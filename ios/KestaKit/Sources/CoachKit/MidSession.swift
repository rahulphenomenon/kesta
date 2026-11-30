import Foundation
import FoundationModels
import TrainingKit

// The athlete talks to the coach mid-workout ("I slept badly", "my knee's playing up"). The
// model reads what they mean and picks from the changes the rules allow for that; the rules
// apply it. The model never makes a session harder and never decides what's safe.

/// What the athlete said mid-session, with the session as it stands.
public struct MidSessionRequest: Sendable {
    public var text: String
    public var archetype: Archetype
    public var mode: CardioMode
    /// The session's steps as they are now, including earlier changes.
    public var steps: [SessionStep]
    /// The step the athlete is on.
    public var currentIndex: Int
    /// Whether the session can still take another change (`TrainingRules.maxAdaptationsPerSession`).
    /// Pain and feeling unwell are handled either way.
    public var canAdapt: Bool

    public init(text: String, archetype: Archetype, mode: CardioMode, steps: [SessionStep], currentIndex: Int, canAdapt: Bool) {
        self.text = text
        self.archetype = archetype
        self.mode = mode
        self.steps = steps
        self.currentIndex = currentIndex
        self.canAdapt = canAdapt
    }
}

/// Something the athlete asked the session to do right now, by voice.
public enum SessionAction: Hashable, Sendable {
    /// Move on from the current step (finish this rep or rest early).
    case skipStep
    /// Finish the workout now, keeping what's done.
    case endSession
}

/// The coach's answer: what it heard, the change the rules allow (if any), and what it says back.
public struct MidSessionResponse: Hashable, Sendable {
    /// Why the session changes. `nil` when nothing changes (feeling good, a question, small talk).
    public var trigger: AdaptationTrigger?
    /// The change to apply to the rest of the session. Always one `TrainingRules.reportOptions`
    /// allows. `nil` when nothing changes.
    public var change: AdaptationChange?
    /// What the coach says back, aloud and on screen.
    public var line: String
    /// A control the athlete asked for by voice, such as skipping this step or ending.
    public var action: SessionAction?

    public init(trigger: AdaptationTrigger?, change: AdaptationChange?, line: String, action: SessionAction? = nil) {
        self.trigger = trigger
        self.change = change
        self.line = line
        self.action = action
    }
}

// MARK: - Structured output

@Generable(description: "What the athlete is telling the coach")
enum ConcernOutput: String, CaseIterable, Sendable {
    case tooHard
    case feelingOff
    case pain
    case unwell
    case feelingGood
    case skipStep
    case endSession
    case other
}

@Generable(description: "A change to the rest of the workout")
enum SessionChangeOutput: String, CaseIterable, Sendable {
    case shorterReps
    case longerRests
    case easierReps
    case fewerReps
    case coolDownNow
    case noChange
}

@Generable(description: "How the coach responds to the athlete mid-workout")
struct MidSessionOutput: Sendable {
    @Guide(description: "What the athlete is telling you")
    var concern: ConcernOutput
    @Guide(description: "The change to make, only one of the allowed changes for that concern")
    var change: SessionChangeOutput
    @Guide(description: "How much. shorterReps: percent shorter, 15 to 40. longerRests: extra seconds of rest, 30 to 90. fewerReps: reps to drop, 1 to 3. Otherwise 0.")
    var amount: Int
    @Guide(description: "One warm sentence answering what they told you, at most fifteen words, no digits. It must not describe any change.")
    var reply: String
}

extension SessionChangeOutput {
    init(_ change: AdaptationChange) {
        self = switch change {
        case .shortenReps: .shorterReps
        case .extendRecovery: .longerRests
        case .easeEffort: .easierReps
        case .dropReps: .fewerReps
        case .coolDownNow: .coolDownNow
        }
    }

    var promptDescription: String {
        switch self {
        case .shorterReps: "shorterReps (the remaining hard reps get a quarter shorter)"
        case .longerRests: "longerRests (a minute more rest between the remaining reps)"
        case .easierReps: "easierReps (same reps, each one a level easier)"
        case .fewerReps: "fewerReps (drop the last few reps)"
        case .coolDownNow: "coolDownNow (no more hard work, straight to the cool-down)"
        case .noChange: "noChange (the session stays as it is)"
        }
    }
}

extension ConcernOutput {
    var trigger: AdaptationTrigger? {
        switch self {
        case .tooHard: .tooHard
        case .feelingOff: .feelingOff
        case .pain: .pain
        case .unwell: .unwell
        case .feelingGood, .skipStep, .endSession, .other: nil
        }
    }

    var promptDescription: String {
        switch self {
        case .tooHard: "tooHard: the effort is too much right now"
        case .feelingOff: "feelingOff: an off day, such as poor sleep, stress, tiredness, heavy legs or a hangover"
        case .pain: "pain: something hurts or an injury is acting up, such as a knee, calf, hip, back or ankle"
        case .unwell: "unwell: dizzy, faint, sick, chest pain or can't catch their breath"
        case .feelingGood: "feelingGood: they feel good or want more"
        case .skipStep: "skipStep: they want to skip or cut short the current step or rep and move on (\"skip this\", \"next\", \"end this rep\")"
        case .endSession: "endSession: they want to stop the whole workout now (\"end the workout\", \"I'm done for today\")"
        case .other: "other: anything else, such as a question or small talk"
        }
    }
}

// MARK: - Prompt

extension PromptLibrary {
    static func midSession(_ request: MidSessionRequest) -> CoachPrompt {
        let steps = request.steps
        let current = steps.indices.contains(request.currentIndex) ? steps[request.currentIndex] : nil
        let reps = steps.indices.filter { steps[$0].role == .work }
        let repNumber = reps.firstIndex(of: request.currentIndex).map { $0 + 1 }
        let left = TrainingRules.workRepsLeft(in: steps, after: request.currentIndex)
        let now: String = switch current?.role {
        case .warmUp?: "warming up"
        case .work?: "in hard rep \(repNumber ?? 1) of \(reps.count)"
        case .recovery?: "recovering between reps"
        case .coolDown?: "cooling down"
        case nil: "between steps"
        }
        let concerns: [ConcernOutput] = [.tooHard, .feelingOff, .pain, .unwell, .feelingGood, .skipStep, .endSession, .other]
        let allowed = concerns.map { concern -> String in
            let options = TrainingRules.reportOptions(for: concern.trigger, steps: steps, after: request.currentIndex, canAdapt: request.canAdapt)
            let names = options.isEmpty ? "noChange" : options.map { SessionChangeOutput($0).rawValue }.joined(separator: ", ")
            return "- \(concern.rawValue): \(names)"
        }
        let changeList = SessionChangeOutput.allCases.map { "- " + $0.promptDescription }
        return CoachPrompt(
            task: .midSession,
            version: 3,
            instructions: coachRole + "\n\n" + """
                The athlete is in the middle of a workout and just spoke to you. Read what they \
                mean, then answer in three parts.
                concern: one of
                \(concerns.map { "- " + $0.promptDescription }.joined(separator: "\n"))
                change: choose ONLY from the allowed changes listed for that concern: the one that \
                best fits what they said and where they are in the session. Easier reps keep the \
                work; more rest helps when they can't recover; shorter reps help when they fade \
                late in each rep; fewer reps when they're spent.
                amount: how much, sized to what they said and how much is left: a bit (shorter by \
                15 to 20 percent, 30 seconds more rest, one rep fewer) up to a lot (40 percent, 90 \
                seconds, three reps). 0 when there's no change.
                reply: one warm sentence, at most fifteen words, answering what they told you, \
                like a coach running beside them. Natural words, never "You said". Kesta adds \
                the sentence about the change itself, so DO NOT describe any change. DO NOT use \
                digits. DO NOT tell them to push through pain or go harder. DO NOT diagnose.
                """,
            text: """
                Workout: \(request.archetype.promptName) on the \(request.mode.promptName)
                Right now: \(now)
                Hard reps left after this step: \(left == 0 ? "none" : "\(left)")
                The changes:
                \(changeList.joined(separator: "\n"))
                Allowed changes by concern:
                \(allowed.joined(separator: "\n"))
                The athlete said: "\(request.text)"
                Task: answer with concern, change and reply.
                """,
            maximumResponseTokens: 160,
            greedy: true,
            cloudReasoning: .light,
            cloudExamples: """
                Examples of good replies:
                Said: "I didn't sleep well last night and I'm feeling it" -> concern feelingOff, change easierReps, reply: "A rough night makes everything feel heavier, and that's okay."
                Said: "my old knee injury is starting to flare up" -> concern pain, change coolDownNow, reply: "Thanks for telling me, let's look after that knee."
                Said: "this is way too much" -> concern tooHard, change shorterReps, reply: "Fair enough, some days the legs just aren't there."
                Said: "I feel amazing" -> concern feelingGood, change noChange, reply: "Love that, you're moving well today."
                Said: "skip this one" -> concern skipStep, change noChange, amount 0, reply: "Sure."
                Said: "I'm done, let's end it here" -> concern endSession, change noChange, amount 0, reply: "Good work today."
                """,
            fitsOnDevice: true
        )
    }
}

// MARK: - Validation

enum MidSessionRules {
    /// Applies the rules to the model's reading. The model's concern stands unless the words
    /// sound like danger; its change stands only if the rules allow it; its reply stands only if
    /// both stood and it passes the copy rules.
    static func response(for output: MidSessionOutput?, request: MidSessionRequest) -> MidSessionResponse {
        let unwell = TrainingRules.soundsUnwell(request.text)
        let concern: ConcernOutput = unwell ? .unwell : (output?.concern ?? fallbackConcern(request.text))
        let trigger = concern.trigger
        let options = TrainingRules.reportOptions(for: trigger, steps: request.steps, after: request.currentIndex, canAdapt: request.canAdapt)
        let chosen = output.flatMap { output in
            options.first { SessionChangeOutput($0) == output.change }.map { sized($0, amount: output.amount, request: request) }
        }
        let change = chosen ?? options.first
        let modelStood = output != nil && !unwell && output?.concern == concern && (chosen != nil || (options.isEmpty && output?.change == .noChange))

        // Controls asked for by voice: skip this step, or end the workout.
        if !unwell, concern == .skipStep || concern == .endSession {
            let action: SessionAction = concern == .skipStep ? .skipStep : .endSession
            // A control needs no feelings acknowledged: the line is code's, short and certain.
            let line = action == .skipStep
                ? String(localized: "On to the next step.", bundle: .module, comment: "Coach mid-session: the athlete asked to skip the current step.")
                : String(localized: "Ending here. Nice work today.", bundle: .module, comment: "Coach mid-session: the athlete asked to end the workout.")
            return MidSessionResponse(trigger: nil, change: nil, line: line, action: action)
        }

        // Safety wording for feeling unwell always comes from code.
        if trigger == .unwell {
            return MidSessionResponse(trigger: .unwell, change: change, line: template(trigger: .unwell, change: change, request: request))
        }
        let acknowledgement = modelStood ? output.flatMap { validatedReply($0.reply) } : nil
        let line = acknowledgement.map { $0 + " " + changeSentence(trigger: trigger, change: change, request: request) }
        return MidSessionResponse(
            trigger: change == nil ? nil : trigger,
            change: change,
            line: line ?? template(trigger: trigger, change: change, request: request)
        )
    }

    /// The allowed change at the size the model asked for, clamped to the rules' limits. Falls
    /// back to the default size when the sized one wouldn't change anything.
    static func sized(_ change: AdaptationChange, amount: Int, request: MidSessionRequest) -> AdaptationChange {
        let resized: AdaptationChange = switch change {
        case .shortenReps: amount > 0 ? .shortenReps(percent: min(max(amount, 15), 40)) : change
        case .extendRecovery: amount > 0 ? .extendRecovery(seconds: min(max(amount, 30), 90)) : change
        case .dropReps:
            amount > 0 ? .dropReps(count: min(max(amount, 1), max(TrainingRules.workRepsLeft(in: request.steps, after: request.currentIndex) - 1, 1), 3)) : change
        case .easeEffort, .coolDownNow: change
        }
        return TrainingRules.changes(resized, steps: request.steps, after: request.currentIndex) ? resized : change
    }

    /// What changes, said by code, so it always matches what the rules did.
    static func changeSentence(trigger: AdaptationTrigger?, change: AdaptationChange?, request: MidSessionRequest) -> String {
        switch change {
        case .easeEffort?:
            String(localized: "Same reps, each one a notch easier, so you still get the work in.", bundle: .module, comment: "Coach mid-session: the remaining reps are one effort level easier.")
        case .shortenReps?:
            String(localized: "The rest of your reps are a little shorter, so hold good form.", bundle: .module, comment: "Coach mid-session: the remaining reps are shorter.")
        case .extendRecovery?:
            String(localized: "You'll get more rest between the remaining reps.", bundle: .module, comment: "Coach mid-session: longer rests.")
        case .dropReps(let count)? where count == 1:
            String(localized: "We'll drop the last rep and keep the quality high.", bundle: .module, comment: "Coach mid-session: one rep fewer.")
        case .dropReps?:
            String(localized: "We'll drop the last few reps and keep the quality high.", bundle: .module, comment: "Coach mid-session: fewer reps.")
        case .coolDownNow?:
            String(localized: "No more hard work today, so ease into your cool-down. If it's sharp or getting worse, stop.", bundle: .module, comment: "Coach mid-session: straight to the cool-down because something hurts.")
        case nil where (trigger == .tooHard || trigger == .feelingOff) && TrainingRules.workRepsLeft(in: request.steps, after: request.currentIndex) == 0:
            String(localized: "This is the last of the hard work, so ease off a touch if you need to. The cool-down is next.", bundle: .module, comment: "Coach mid-session: too hard on the last rep, with nothing left to change.")
        case nil where trigger != nil && !request.canAdapt:
            String(localized: "The session has had all the changes it can take, so skip a step or end whenever you need.", bundle: .module, comment: "Coach mid-session: no more changes allowed.")
        case nil:
            String(localized: "The session stays as planned, so keep to the planned effort.", bundle: .module, comment: "Coach mid-session: nothing changes.")
        }
    }

    /// The model's one sentence, if it passes the copy rules and doesn't describe a change: the
    /// change is said by code.
    static func validatedReply(_ raw: String) -> String? {
        guard let text = CopyRules.validatedText(CopyRules.asSentence(raw), maxSentences: 1, maxWords: 18, allowsDigits: false),
              !CopyRules.mentionsStrength(text), !CopyRules.mentionsEvent(text)
        else { return nil }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        // Never pushes harder mid-session, and leaves the change to code.
        guard words.isDisjoint(with: ["harder", "faster", "extra", "push", "through", "shorter", "fewer", "longer", "easier", "cool", "drop", "dropping", "rest", "reps", "rep", "stop"]) else { return nil }
        return text
    }

    /// Without a model, a few plain words still get the right care.
    static func fallbackConcern(_ text: String) -> ConcernOutput {
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let pain = ["hurt", "pain", "injur", "knee", "ankle", "calf", "hamstring", "achilles", "shin", "hip", "back", "twinge", "tweak", "pulled", "sore", "cramp"]
        let off = ["sleep", "slept", "tired", "exhausted", "stress", "hungover", "heavy legs", "drained", "no energy", "flat", "rough day", "off today"]
        let hard = ["too hard", "too much", "can't keep", "cannot keep", "dying", "struggling", "easier", "slow down", "break"]
        let end = ["end the workout", "end workout", "end the session", "stop the workout", "finish the workout", "i'm done", "im done", "i am done", "call it a day", "that's enough", "done for today"]
        let skip = ["skip", "next one", "next step", "move on", "this rep", "this interval", "the rep", "cut this", "done with this"]
        if pain.contains(where: lower.contains) { return .pain }
        // "I'm done with this rep" is a skip, so skipping is checked first.
        if skip.contains(where: lower.contains) { return .skipStep }
        if end.contains(where: lower.contains) { return .endSession }
        if off.contains(where: lower.contains) { return .feelingOff }
        if hard.contains(where: lower.contains) { return .tooHard }
        return .other
    }

    static func template(trigger: AdaptationTrigger?, change: AdaptationChange?, request: MidSessionRequest) -> String {
        guard let trigger, let change else {
            if trigger == .tooHard || trigger == .feelingOff, TrainingRules.workRepsLeft(in: request.steps, after: request.currentIndex) == 0 {
                return changeSentence(trigger: trigger, change: nil, request: request)
            }
            // Only a report that asked for a change hits the limit; feeling good never does.
            if trigger != nil, !request.canAdapt {
                return String(localized: "You've had all the changes one session can take. Skip a step or end whenever you need.", bundle: .module, comment: "Coach reply mid-session when no more changes are allowed.")
            }
            return String(localized: "Heard you. The session stays as it is, so keep to the planned effort.", bundle: .module, comment: "Coach reply mid-session when nothing changes.")
        }
        return SessionTemplates.adaptation(AdaptationContext(trigger: trigger, change: change, mode: request.mode, repsLeft: TrainingRules.workRepsLeft(in: request.steps, after: request.currentIndex)))
    }
}

extension MidSessionResponse {
    /// A short, clear control ("skip this", "I'm done") answered at once by code, without a
    /// model, so the session reacts while the athlete is still mid-rep. Nil when the words are
    /// longer, unclear, or carry something a coach should hear, such as pain or feeling unwell.
    public static func immediate(for request: MidSessionRequest) -> MidSessionResponse? {
        let words = request.text.split(whereSeparator: \.isWhitespace).count
        guard words <= 8, !TrainingRules.soundsUnwell(request.text) else { return nil }
        let concern = MidSessionRules.fallbackConcern(request.text)
        guard concern == .skipStep || concern == .endSession else { return nil }
        let response = MidSessionRules.response(for: nil, request: request)
        return response.action == nil ? nil : response
    }
}
