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

/// The coach's answer: what it heard, the change the rules allow (if any), and what it says back.
public struct MidSessionResponse: Hashable, Sendable {
    /// Why the session changes. `nil` when nothing changes (feeling good, a question, small talk).
    public var trigger: AdaptationTrigger?
    /// The change to apply to the rest of the session. Always one `TrainingRules.reportOptions`
    /// allows. `nil` when nothing changes.
    public var change: AdaptationChange?
    /// What the coach says back, aloud and on screen.
    public var line: String

    public init(trigger: AdaptationTrigger?, change: AdaptationChange?, line: String) {
        self.trigger = trigger
        self.change = change
        self.line = line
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
    @Guide(description: "What you say back: one or two short spoken sentences, at most thirty words, no digits")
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
        case .feelingGood, .other: nil
        }
    }

    var promptDescription: String {
        switch self {
        case .tooHard: "tooHard: the effort is too much right now"
        case .feelingOff: "feelingOff: an off day, such as poor sleep, stress, tiredness, heavy legs or a hangover"
        case .pain: "pain: something hurts or an injury is acting up, such as a knee, calf, hip, back or ankle"
        case .unwell: "unwell: dizzy, faint, sick, chest pain or can't catch their breath"
        case .feelingGood: "feelingGood: they feel good or want more"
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
        let concerns: [ConcernOutput] = [.tooHard, .feelingOff, .pain, .unwell, .feelingGood, .other]
        let allowed = concerns.map { concern -> String in
            let options = TrainingRules.reportOptions(for: concern.trigger, steps: steps, after: request.currentIndex, canAdapt: request.canAdapt)
            let names = options.isEmpty ? "noChange" : options.map { SessionChangeOutput($0).rawValue }.joined(separator: ", ")
            return "- \(concern.rawValue): \(names)"
        }
        let changeList = SessionChangeOutput.allCases.map { "- " + $0.promptDescription }
        return CoachPrompt(
            task: .midSession,
            version: 1,
            instructions: coachRole + "\n\n" + """
                The athlete is in the middle of a workout and just spoke to you. Read what they \
                mean, then answer in three parts.
                concern: one of
                \(concerns.map { "- " + $0.promptDescription }.joined(separator: "\n"))
                change: choose ONLY from the allowed changes listed for that concern. Prefer the \
                first unless what they said fits another better.
                reply: what you say back through their headphones. One or two short sentences, at \
                most thirty words, using "you". First show you heard them, in their own terms. \
                Then say the change plainly, without numbers. Calm and kind. DO NOT use digits. \
                DO NOT tell them to push through pain or go harder. DO NOT diagnose. If nothing \
                changes, say so and encourage the planned effort.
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
                Said: "I didn't sleep well last night and I'm feeling it" -> concern feelingOff, change easierReps, reply: "Poor sleep makes everything feel harder. Same reps, but each one a notch easier, so you still get the work in."
                Said: "my old knee injury is starting to flare up" -> concern pain, change coolDownNow, reply: "Let's not risk that knee. No more hard work today, ease into your cool-down."
                Said: "this is way too much" -> concern tooHard, change shorterReps, reply: "Fair enough. The rest of the reps are shorter, so hold good form and finish strong."
                Said: "I feel amazing" -> concern feelingGood, change noChange, reply: "Good to hear. Stay at the planned effort and bank the quality."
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
        let chosen = output.flatMap { output in options.first { SessionChangeOutput($0) == output.change } }
        let change = chosen ?? options.first
        let modelStood = output != nil && !unwell && output?.concern == concern && (chosen != nil || (options.isEmpty && output?.change == .noChange))

        // Safety wording for feeling unwell always comes from code.
        if trigger == .unwell {
            return MidSessionResponse(trigger: .unwell, change: change, line: template(trigger: .unwell, change: change, request: request))
        }
        var line = modelStood ? output.flatMap { validatedReply($0.reply, changes: change != nil) } : nil
        if trigger == .pain, let reply = line {
            line = reply + " " + String(localized: "If it's sharp or getting worse, stop.", bundle: .module, comment: "Added after the coach's reply when the athlete reports pain mid-session.")
        }
        return MidSessionResponse(
            trigger: change == nil ? nil : trigger,
            change: change,
            line: line ?? template(trigger: trigger, change: change, request: request)
        )
    }

    /// A reply that passes the copy rules. A reply for no change mustn't sound like a change.
    static func validatedReply(_ raw: String, changes: Bool) -> String? {
        guard let text = CopyRules.validatedText(CopyRules.asSentence(raw), maxSentences: 2, maxWords: 32, allowsDigits: false),
              !CopyRules.mentionsStrength(text), !CopyRules.mentionsEvent(text)
        else { return nil }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        // Never pushes harder mid-session.
        guard words.isDisjoint(with: ["harder", "faster", "extra", "push", "through"]) else { return nil }
        if !changes, !words.isDisjoint(with: ["shorter", "fewer", "longer", "easier", "cool", "drop", "dropping"]) { return nil }
        return text
    }

    /// Without a model, a few plain words still get the right care.
    static func fallbackConcern(_ text: String) -> ConcernOutput {
        let lower = text.lowercased()
        let pain = ["hurt", "pain", "injur", "knee", "ankle", "calf", "hamstring", "achilles", "shin", "hip", "back", "twinge", "tweak", "pulled", "sore", "cramp"]
        let off = ["sleep", "slept", "tired", "exhausted", "stress", "hungover", "heavy legs", "drained", "no energy", "flat", "rough day", "off today"]
        let hard = ["too hard", "too much", "can't keep", "cannot keep", "dying", "struggling", "easier", "slow down", "break"]
        if pain.contains(where: lower.contains) { return .pain }
        if off.contains(where: lower.contains) { return .feelingOff }
        if hard.contains(where: lower.contains) { return .tooHard }
        return .other
    }

    static func template(trigger: AdaptationTrigger?, change: AdaptationChange?, request: MidSessionRequest) -> String {
        guard let trigger, let change else {
            if !request.canAdapt {
                return String(localized: "You've had all the changes one session can take. Skip a step or end whenever you need.", bundle: .module, comment: "Coach reply mid-session when no more changes are allowed.")
            }
            return String(localized: "Heard you. The session stays as it is, so keep to the planned effort.", bundle: .module, comment: "Coach reply mid-session when nothing changes.")
        }
        return SessionTemplates.adaptation(AdaptationContext(trigger: trigger, change: change, mode: request.mode, repsLeft: TrainingRules.workRepsLeft(in: request.steps, after: request.currentIndex)))
    }
}
