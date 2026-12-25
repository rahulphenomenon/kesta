import Foundation
import TrainingKit

/// Kesta's AI coach. Every AI call in the app goes through this protocol.
///
/// Methods never throw: when no model can answer, the coach returns a rules-based value with
/// `source == .rules`, so the app always works (docs/ARCHITECTURE.md §1, design rule 2).
public protocol Coach: Sendable {
    /// One short greeting line. Proves the full AI path (routing, model, structured output,
    /// output rules) without touching training data.
    func connectionCheck() async -> CoachResult<CoachGreeting>

    /// The coach's choices for a new training block, inside the frame the rules set. The rules
    /// validate every choice again when they build the block (`RuleBasedPlanner`). Falls back to
    /// the rules' own plan, with `guidance == nil`.
    func outlineBlock(for frame: PlanFrame) async -> CoachResult<BlockOutline>

    /// One spoken line on a mid-session change the rules already made. On-device first, so it
    /// works offline; falls back to a template.
    func phraseAdaptation(_ context: AdaptationContext) async -> CoachResult<String>

    /// The coach's note after a session: what it did and what comes next. Falls back to a template.
    func debriefNote(_ context: DebriefContext) async -> CoachResult<String>

    /// The athlete's words about their plan as one edit the rules can check, or `nil` when the
    /// request isn't one Kesta can make. On-device first. Falls back to `nil`.
    func interpretPlanEdit(_ request: PlanEditRequest) async -> CoachResult<PlanEdit?>

    /// The athlete's words mid-session ("I slept badly", "my knee hurts"): what they mean, the
    /// change the rules allow for it, and what the coach says back. Gemini first, the on-device
    /// model when there's no signal, then keyword rules. Danger and pain are answered by code,
    /// without a model, and always end the hard work.
    func respondMidSession(_ request: MidSessionRequest) async -> CoachResult<MidSessionResponse>

    /// A message in the Coach tab. Gemini answers as an agent with tools over the athlete's
    /// profile, plan, history and fitness, and may propose one plan change, which the rules
    /// check before the athlete sees it. Without the cloud, the on-device model answers from the
    /// same facts. A message about danger, injury, illness, self-harm or disordered eating gets
    /// a fixed reply from code and never reaches a model. `activity` reports what the coach is doing, for a live status line.
    func converse(_ request: CoachConversationRequest, activity: @escaping CoachActivityHandler) async -> CoachResult<CoachTurn>

    /// A spoken cue rendered by Gemini text-to-speech, as WAV audio. `nil` when the cloud voice
    /// is off, offline, or the request fails: the caller then speaks with the iPhone's voice.
    /// Each call is one cloud request, so callers cache the result.
    func speech(for line: String) async -> SpokenAudio?

    /// Loads the on-device model ahead of the first request, so the first answer isn't slowed by
    /// model loading. Free, local, and a no-op when the model is unavailable. Runs off the
    /// caller's actor: loading takes seconds and must never hold up the UI.
    @concurrent func prewarm() async
}

/// Audio for one spoken line.
public struct SpokenAudio: Sendable {
    /// WAV audio (16-bit PCM, 24 kHz, mono).
    public let wav: Data
    /// The model and voice that spoke it, so a cache can tell versions apart.
    public let voice: String

    public init(wav: Data, voice: String) {
        self.wav = wav
        self.voice = voice
    }
}

/// The output of `Coach.connectionCheck()`.
public struct CoachGreeting: Hashable, Sendable {
    public let line: String

    public init(line: String) {
        self.line = line
    }
}

/// The output of `Coach.outlineBlock(for:)`.
public struct BlockOutline: Hashable, Sendable {
    /// The coach's choices, or `nil` when the rules planned alone.
    public let guidance: PlanGuidance?
    /// Two sentences on the plan's approach, in the coach's voice.
    public let reason: String

    public init(guidance: PlanGuidance?, reason: String) {
        self.guidance = guidance
        self.reason = reason
    }

    /// How many of the coach's choices the rules replaced. Zero for rules-only outlines.
    public var replacedChoices: Int { _replacedChoices }
    private var _replacedChoices = 0

    /// Turns a model's choices into an outline. AI proposes, rules decide: any session type the
    /// frame doesn't allow is replaced by the rules' choice, and a sentence that breaks the copy
    /// rules is replaced by the standard one. The explanation is written from the choices that
    /// stand, so it always matches the plan.
    static func validated(slots: [SlotGuidance], easyGrowth: EasyProgression, fit: String, frame: PlanFrame) -> BlockOutline {
        let resolved = frame.resolve(slots)
        var replaced = resolved.replaced
        let checkedFit = CopyRules.validatedText(CopyRules.asSentence(fit), maxSentences: 1, maxWords: 25, allowsDigits: false)
            .flatMap { CopyRules.mentionsStrength($0) || (frame.goal != .trainForEvent && CopyRules.mentionsEvent($0)) ? nil : $0 }
        if checkedFit == nil { replaced += 1 }
        var outline = BlockOutline(
            guidance: PlanGuidance(hardSlots: resolved.slots, easyMinutes: easyGrowth.minutes(in: frame)),
            reason: PlanStory.progression(slots: resolved.slots, frame: frame) + " " + (checkedFit ?? CoachTemplates.planFit)
        )
        outline._replacedChoices = replaced
        return outline
    }

    /// The rules' own plan, explained the same way.
    static func rulesOnly(frame: PlanFrame) -> BlockOutline {
        BlockOutline(guidance: nil, reason: PlanStory.progression(slots: frame.defaults.hardSlots, frame: frame) + " " + CoachTemplates.planFit)
    }
}
