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
        return CoachPrompt(
            task: .debrief,
            version: 4,
            instructions: coachRole + "\n\n" + """
                Write the coach's note after a session, to the athlete, using "you". \
                Write one sentence of at most twenty words that links how the session felt to \
                what it trains, using the words given for what it trains. If it felt hard or too \
                hard, or was eased or cut short, say plainly that is fine. Hard reps are hard, \
                never steady or easy. DO NOT use digits. DO NOT mention what comes next. DO NOT \
                praise with hype.
                """,
            text: facts.joined(separator: "\n") + "\nTask: write the note.",
            maximumResponseTokens: 140,
            greedy: true,
            fitsOnDevice: true
        )
    }
}

/// The coach's words when no model answers, for callers that show something before the model does.
public enum SessionLines {
    public static func adaptation(_ context: AdaptationContext) -> String {
        SessionTemplates.adaptation(context)
    }

    /// The note for a session in which the athlete said something hurt or they felt unwell,
    /// written by code. `nil` when the coach can write it.
    public static func safetyDebrief(for record: SessionRecord) -> String? {
        SafetyReplies.debrief(for: record.adaptations.map(\.trigger))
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
              !CopyRules.mentionsStrength(today), !CopyRules.mentionsEvent(today)
        else { return nil }
        let words = Set(today.lowercased().split { !$0.isLetter }.map(String.init))
        if context.archetype.isHard {
            guard words.isDisjoint(with: ["steady", "easy", "gentle", "relaxed"]) else { return nil }
        }
        // What comes next is a plan fact, so code says it (as with the plan's own explanation).
        guard words.isDisjoint(with: ["next", "tomorrow", "repeat", "progress", "plan"]) else { return nil }
        // What comes next is said by the app, from the rules' own change.
        return today
    }

    static func adaptation(_ context: AdaptationContext) -> String {
        switch (context.trigger, context.change) {
        case (.heartRateHigh, _):
            String(localized: "Your heart rate is running high, so the next reps are a little shorter.", bundle: .module, comment: "Spoken when Kesta shortens the remaining reps because heart rate is high.")
        case (.slowRecovery, _):
            String(localized: "Your heart rate is slow to come down, so the rest is longer.", bundle: .module, comment: "Spoken when Kesta lengthens recoveries because heart rate stays high.")
        case (.tooHard, .shortenReps):
            String(localized: "You asked for easier, so the next reps are a little shorter.", bundle: .module, comment: "Spoken when the athlete taps Easier and picks shorter reps.")
        case (.tooHard, .extendRecovery):
            String(localized: "You asked for easier, so the rest between reps is longer.", bundle: .module, comment: "Spoken when the athlete taps Easier and picks more rest.")
        case (_, .coolDownNow) where context.trigger == .unwell:
            SafetyReplies.unwellMidSession
        case (_, .coolDownNow):
            SafetyReplies.painMidSession
        case (.feelingOff, .easeEffort):
            String(localized: "Off days happen. Same reps, each one a notch easier, so you still get the work in.", bundle: .module, comment: "Spoken when the athlete says they're off today and Kesta lowers the effort.")
        case (_, .easeEffort):
            String(localized: "Let's bring it down a notch. Same reps, a little easier on each one.", bundle: .module, comment: "Spoken when Kesta lowers the effort of the remaining reps.")
        case (_, .dropReps):
            String(localized: "We'll do fewer reps today. Quality over quantity.", bundle: .module, comment: "Spoken when Kesta removes some of the remaining reps.")
        case (_, .shortenReps):
            String(localized: "The next reps are a little shorter. Keep the effort honest.", bundle: .module, comment: "Spoken when Kesta shortens the remaining reps after the athlete's report.")
        case (_, .extendRecovery):
            String(localized: "You'll get more rest between the remaining reps.", bundle: .module, comment: "Spoken when Kesta lengthens rests after the athlete's report.")
        }
    }

    static func debrief(_ context: DebriefContext) -> String {
        if let safety = SafetyReplies.debrief(for: context.adaptations) { return safety }
        let today: String = switch context.rating {
        case .easy, .right:
            String(localized: "That session built the top end of your aerobic fitness.", bundle: .module, comment: "Debrief note when the session felt right.")
        case .hard:
            String(localized: "That was a solid, demanding session for your heart and lungs.", bundle: .module, comment: "Debrief note when the session felt hard.")
        case .tooHard:
            String(localized: "Easing off today was the right call, and the work you did still counts.", bundle: .module, comment: "Debrief note when the session felt too hard.")
        }
        return today
    }

    /// What the rules did to the next similar session, said plainly. Always true, because the
    /// rules wrote it.
    static func next(_ context: DebriefContext) -> String {
        switch context.adjustment {
        case .fewerReps?:
            String(localized: "Your next similar session has one rep fewer.", bundle: .module, comment: "Debrief note when the next session loses a rep.")
        case .moreRecovery?:
            String(localized: "Your next similar session has more rest between reps.", bundle: .module, comment: "Debrief note when the next session gets more rest.")
        case .repeatSession?:
            String(localized: "Your next similar session repeats this one before moving on.", bundle: .module, comment: "Debrief note when the next session repeats this one.")
        case .easyWeek?:
            String(localized: "Your next week is easy sessions only, so you can recover.", bundle: .module, comment: "Debrief note when harder sessions became easy ones after pain or feeling unwell.")
        case .asPlanned?, nil:
            String(localized: "Your plan carries on as planned.", bundle: .module, comment: "Debrief note when the plan is unchanged.")
        }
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
        case .swim: "swim"
        }
    }
}

extension Archetype {
    var promptName: String {
        switch self {
        case .easyAerobic: "easy aerobic session"
        case .longAerobic: "long easy session"
        case .tempo: "tempo session"
        case .norwegian4x4: "four by four intervals"
        case .longIntervals: "long intervals"
        case .shortIntervals: "thirty-thirty intervals"
        case .ronnestad30_15: "thirty-fifteen intervals"
        case .hills: "hill repeats"
        case .sprintIntervals: "sprint intervals"
        case .benchmark: "fitness test"
        case .custom: "workout the athlete built"
        }
    }
}

extension Archetype {
    var promptPurpose: String {
        switch self {
        case .easyAerobic, .longAerobic: "the aerobic base, at an easy conversational effort"
        case .tempo: "the effort you can hold for a long time"
        case .norwegian4x4, .longIntervals: "the top of your aerobic fitness, with long hard efforts near your ceiling"
        case .shortIntervals, .ronnestad30_15: "the top of your aerobic fitness, with short hard reps close to your maximum"
        case .hills: "power on climbs"
        case .sprintIntervals: "top-end power"
        case .benchmark: "a measure of current fitness"
        case .custom: "the workout the athlete chose"
        }
    }
}

extension AdaptationTrigger {
    var promptReason: String {
        switch self {
        case .heartRateHigh: "heart rate stayed above the target zone during a rep"
        case .slowRecovery: "heart rate did not come down enough during the rest"
        case .tooHard: "the athlete says it feels too hard"
        case .feelingOff: "the athlete says they're off today, from poor sleep, stress or tiredness"
        case .pain: "the athlete says something hurts"
        case .unwell: "the athlete says they feel unwell"
        }
    }
}

extension AdaptationChange {
    var promptDescription: String {
        switch self {
        case .shortenReps: "the remaining hard reps are a quarter shorter"
        case .extendRecovery: "the rest between the remaining reps is longer"
        case .easeEffort: "the remaining reps are one effort level easier, same length"
        case .dropReps: "the last few reps are dropped"
        case .coolDownNow: "no more hard work, straight to the cool-down"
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
        case .easyWeek: "is an easy one, like the rest of the week"
        }
    }
}
