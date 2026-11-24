import Foundation
import FoundationModels
import TrainingKit

// The coach's words during and after a session. The rules have already decided what changes;
// the coach only says it (docs/ARCHITECTURE.md §4.1, adaptInSession and debrief).

/// What the coach needs to phrase a mid-session change.
public struct AdaptationContext: Hashable, Sendable {
    public var trigger: AdaptationTrigger
    public var change: AdaptationChange
    public var mode: CardioMode
    /// Work reps still to come after this change.
    public var repsLeft: Int

    public init(trigger: AdaptationTrigger, change: AdaptationChange, mode: CardioMode, repsLeft: Int) {
        self.trigger = trigger
        self.change = change
        self.mode = mode
        self.repsLeft = repsLeft
    }
}

/// What the coach needs to write the debrief note. Only facts the session recorded.
public struct DebriefContext: Hashable, Sendable {
    public var archetype: Archetype
    public var mode: CardioMode
    public var rating: EffortRating
    public var plannedReps: Int
    public var completedReps: Int
    /// How long each hard rep was planned to last, when the session had reps.
    public var repSeconds: Int?
    public var adaptations: [AdaptationTrigger]
    public var endedEarly: Bool
    /// What the rules did to the next similar session.
    public var adjustment: PlanAdjustment.Kind?

    public init(archetype: Archetype, mode: CardioMode, rating: EffortRating, plannedReps: Int, completedReps: Int, repSeconds: Int? = nil, adaptations: [AdaptationTrigger], endedEarly: Bool, adjustment: PlanAdjustment.Kind?) {
        self.repSeconds = repSeconds
        self.archetype = archetype
        self.mode = mode
        self.rating = rating
        self.plannedReps = plannedReps
        self.completedReps = completedReps
        self.adaptations = adaptations
        self.endedEarly = endedEarly
        self.adjustment = adjustment
    }
}

@Generable(description: "One line the coach says aloud mid-session")
struct SpokenLineOutput: Sendable {
    @Guide(description: "One short spoken sentence of at most fifteen words, with no digits")
    var line: String
}

@Generable(description: "The coach's note after a session")
struct DebriefNoteOutput: Sendable {
    @Guide(description: "What today's session did for the athlete's fitness, in one sentence")
    var today: String
    @Guide(description: "What comes next in the plan, in one sentence")
    var next: String
}

extension PromptLibrary {
    static func adaptInSession(_ context: AdaptationContext) -> CoachPrompt {
        CoachPrompt(
            task: .adaptInSession,
            version: 2,
            instructions: coachRole + "\n\n" + """
                The athlete is mid-workout and will hear your line through headphones. Kesta's \
                rules already changed the rest of the session. Write exactly one sentence of at \
                most fifteen words, to the athlete, using "you", that gives the reason and then \
                the change, joined by "so". For example: Your heart rate is running high, so the \
                next reps are a little shorter. DO NOT use digits. DO NOT tell them to push \
                harder. DO NOT add anything else.
                """,
            text: """
                Machine: \(context.mode.promptName)
                Why: \(context.trigger.promptReason)
                Change: \(context.change.promptDescription)
                Hard reps left: \(context.repsLeft == 0 ? "none" : "\(context.repsLeft)")
                Task: write the line.
                """,
            maximumResponseTokens: 60,
            greedy: true,
            fitsOnDevice: true
        )
    }

    static func debrief(_ context: DebriefContext) -> CoachPrompt {
        var facts = [
            "Session: \(context.archetype.promptName) on the \(context.mode.promptName)",
            "What it trains: \(context.archetype.promptPurpose)",
            "How it felt to the athlete: \(context.rating.promptName)",
        ]
        if context.plannedReps > 1 {
            let length = context.repSeconds.map { $0 >= 60 ? " of \($0 / 60) minutes each" : " of \($0) seconds each" } ?? ""
            facts.append("Hard reps: \(context.completedReps) of \(context.plannedReps) done\(length)")
        }
        if !context.adaptations.isEmpty {
            facts.append("Mid-session, Kesta eased the session: \(context.adaptations.map(\.promptReason).joined(separator: "; "))")
        }
        if context.endedEarly { facts.append("The athlete ended the session early") }
        facts.append("Next similar session: \(context.adjustment?.promptDescription ?? "goes ahead as planned")")
        return CoachPrompt(
            task: .debrief,
            version: 3,
            instructions: coachRole + "\n\n" + """
                Write the coach's note after a session, to the athlete, using "you". \
                Today: one sentence on what this session did for their fitness, using the words \
                given for what it trains. Hard reps are hard, never steady or easy. Next: one full sentence, using "you", on what your next similar session will be. Each at most eighteen \
                words. DO NOT use digits. DO NOT praise effort with hype. If the session was cut \
                short, say that is fine and why.
                """,
            text: facts.joined(separator: "\n") + "\nTask: write the note.",
            maximumResponseTokens: 140,
            greedy: true,
            fitsOnDevice: true
        )
    }
}

enum SessionTemplates {
    /// A spoken line that passes the copy rules, or `nil`.
    static func validated(_ output: SpokenLineOutput) -> String? {
        CopyRules.validatedText(CopyRules.asSentence(output.line), maxSentences: 1, maxWords: 16, allowsDigits: false)
            .flatMap { CopyRules.mentionsStrength($0) || CopyRules.mentionsEvent($0) ? nil : $0 }
    }

    /// A debrief note that passes the copy rules, or `nil`. A note that calls hard work easy or
    /// steady contradicts the session, so it's rejected too.
    static func validated(_ output: DebriefNoteOutput, context: DebriefContext) -> String? {
        guard let today = CopyRules.validatedText(CopyRules.asSentence(output.today), maxSentences: 1, maxWords: 22, allowsDigits: false),
              let next = CopyRules.validatedText(CopyRules.asSentence(output.next), maxSentences: 1, maxWords: 22, allowsDigits: false)
        else { return nil }
        let text = today + " " + next
        guard !CopyRules.mentionsStrength(text), !CopyRules.mentionsEvent(text) else { return nil }
        if context.archetype.isHard {
            let words = Set(today.lowercased().split { !$0.isLetter }.map(String.init))
            guard words.isDisjoint(with: ["steady", "easy", "gentle", "relaxed"]) else { return nil }
        }
        return text
    }

    static func adaptation(_ change: AdaptationChange) -> String {
        switch change {
        case .shortenReps:
            String(localized: "Your heart rate is running high, so the rest of your reps are shorter.", bundle: .module, comment: "Spoken when Kesta shortens the remaining reps.")
        case .extendRecovery:
            String(localized: "You get a little more rest between the remaining reps.", bundle: .module, comment: "Spoken when Kesta lengthens the remaining recoveries.")
        }
    }

    static func debrief(_ context: DebriefContext) -> String {
        let today: String = switch context.rating {
        case .easy, .right:
            String(localized: "That session built the top end of your aerobic fitness.", bundle: .module, comment: "Debrief note when the session felt right.")
        case .hard:
            String(localized: "That was a solid, demanding session for your heart and lungs.", bundle: .module, comment: "Debrief note when the session felt hard.")
        case .tooHard:
            String(localized: "Easing off today was the right call, and the work you did still counts.", bundle: .module, comment: "Debrief note when the session felt too hard.")
        }
        let next: String = switch context.adjustment {
        case .fewerReps?, .moreRecovery?:
            String(localized: "Your next similar session is a little gentler.", bundle: .module, comment: "Debrief note when the next session was eased.")
        case .repeatSession?:
            String(localized: "Next time you repeat this session before moving on.", bundle: .module, comment: "Debrief note when the next session repeats this one.")
        case .asPlanned?, nil:
            String(localized: "Your plan carries on as planned.", bundle: .module, comment: "Debrief note when the plan is unchanged.")
        }
        return today + " " + next
    }
}

extension CardioMode {
    var promptName: String {
        switch self {
        case .outdoorRun: "outdoor run"
        case .treadmill: "treadmill"
        case .outdoorRide: "outdoor ride"
        case .indoorBike: "indoor bike"
        case .rower: "rower"
        case .skiErg: "ski erg"
        case .elliptical: "elliptical"
        case .airBike: "air bike"
        case .walkHike: "walk"
        }
    }
}

extension Archetype {
    var promptName: String {
        switch self {
        case .easyAerobic: "easy aerobic session"
        case .tempo: "tempo session"
        case .norwegian4x4: "four by four intervals"
        case .longIntervals: "long intervals"
        case .shortIntervals: "thirty-thirty intervals"
        case .ronnestad30_15: "thirty-fifteen intervals"
        case .hills: "hill repeats"
        case .sprintIntervals: "sprint intervals"
        case .benchmark: "fitness test"
        }
    }
}

extension Archetype {
    var promptPurpose: String {
        switch self {
        case .easyAerobic: "the aerobic base, at an easy conversational effort"
        case .tempo: "the effort you can hold for a long time"
        case .norwegian4x4, .longIntervals: "the top of your aerobic fitness, with long hard efforts near your ceiling"
        case .shortIntervals, .ronnestad30_15: "the top of your aerobic fitness, with short hard reps close to your maximum"
        case .hills: "power on climbs"
        case .sprintIntervals: "top-end power"
        case .benchmark: "a measure of current fitness"
        }
    }
}

extension AdaptationTrigger {
    var promptReason: String {
        switch self {
        case .heartRateHigh: "heart rate stayed above the target zone during a rep"
        case .slowRecovery: "heart rate did not come down enough during the rest"
        case .tooHard: "the athlete tapped Easier because it feels too hard"
        }
    }
}

extension AdaptationChange {
    var promptDescription: String {
        switch self {
        case .shortenReps: "the remaining hard reps are a quarter shorter"
        case .extendRecovery: "the rest between the remaining reps is longer"
        }
    }
}

extension EffortRating {
    var promptName: String {
        switch self {
        case .easy: "easy"
        case .right: "about right"
        case .hard: "hard"
        case .tooHard: "too hard"
        }
    }
}

extension PlanAdjustment.Kind {
    var promptDescription: String {
        switch self {
        case .asPlanned: "goes ahead as planned"
        case .repeatSession: "repeats today's session instead of progressing"
        case .fewerReps: "has one rep fewer"
        case .moreRecovery: "has more rest between reps"
        }
    }
}
