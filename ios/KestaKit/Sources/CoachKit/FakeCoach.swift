import Foundation
import TrainingKit

/// A deterministic coach for SwiftUI previews, tests and fixture-driven development.
/// It never calls a model.
public struct FakeCoach: Coach {
    public var source: CoachSource
    public var latency: Duration

    /// - Parameters:
    ///   - source: the path to pretend answered.
    ///   - latency: a delay before answering, to preview loading states.
    public init(source: CoachSource = .onDevice, latency: Duration = .zero) {
        self.source = source
        self.latency = latency
    }

    @concurrent public func prewarm() async {}

    public func connectionCheck() async -> CoachResult<CoachGreeting> {
        if latency > .zero {
            try? await Task.sleep(for: latency)
        }
        let line = source == .rules ? CoachTemplates.greeting : "Good to see you. Let's warm up and get to work."
        return CoachResult(
            value: CoachGreeting(line: line),
            source: source,
            task: .connectionCheck,
            promptVersion: PromptLibrary.connectionCheck.version,
            attempts: attempts
        )
    }

    /// The rules' defaults with gradual easy growth, so previews show a coach-shaped plan.
    public func outlineBlock(for frame: PlanFrame) async -> CoachResult<BlockOutline> {
        if latency > .zero {
            try? await Task.sleep(for: latency)
        }
        let outline = source == .rules
            ? BlockOutline.rulesOnly(frame: frame)
            : BlockOutline.validated(
                slots: frame.defaults.hardSlots,
                easyGrowth: .gradual,
                fit: "That builds your fitness steadily on the days you have.",
                frame: frame
            )
        return CoachResult(value: outline, source: source, task: .outlineBlock, promptVersion: 1, attempts: attempts)
    }

    public func phraseAdaptation(_ context: AdaptationContext) async -> CoachResult<String> {
        if latency > .zero { try? await Task.sleep(for: latency) }
        return CoachResult(value: SessionTemplates.adaptation(context), source: source, task: .adaptInSession, promptVersion: 1, attempts: attempts)
    }

    public func debriefNote(_ context: DebriefContext) async -> CoachResult<String> {
        if latency > .zero { try? await Task.sleep(for: latency) }
        return CoachResult(value: SessionTemplates.debrief(context), source: source, task: .debrief, promptVersion: 1, attempts: attempts)
    }

    /// Previews and tests: a few plain requests, read by keyword.
    public func interpretPlanEdit(_ request: PlanEditRequest) async -> CoachResult<PlanEdit?> {
        let text = request.text.lowercased()
        var edit: PlanEdit?
        if text.contains("swim"), text.contains("add") { edit = .setMachines(request.machines.union([.swim])) }
        if text.contains("away") || text.contains("travel") || text.contains("holiday") || text.contains("vacation"), let first = request.upcoming.first {
            let from = request.calendar.startOfDay(for: first.date)
            let through = request.calendar.date(byAdding: .day, value: 6, to: from) ?? from
            let wednesday = (0...6).compactMap { request.calendar.date(byAdding: .day, value: $0, to: from) }
                .first { request.calendar.component(.weekday, from: $0) == 4 }
            edit = .away(from: from, through: through, trainOn: text.contains("wednesday") ? Set([wednesday].compactMap(\.self)) : [])
        }
        return CoachResult(value: edit, source: source, task: .interpretEdit, promptVersion: 1, attempts: attempts)
    }

    /// Previews and tests: the rules read the words by keyword.
    public func respondMidSession(_ request: MidSessionRequest) async -> CoachResult<MidSessionResponse> {
        if let immediate = MidSessionResponse.immediate(for: request) {
            return CoachResult(value: immediate, source: .rules, task: .midSession, promptVersion: 1, attempts: [])
        }
        if latency > .zero { try? await Task.sleep(for: latency) }
        return CoachResult(value: MidSessionRules.response(for: nil, request: request), source: source, task: .midSession, promptVersion: 1, attempts: attempts)
    }

    /// Previews and tests: edits by keyword, otherwise a fixed answer, with the activity a real
    /// turn would report.
    public func converse(_ request: CoachConversationRequest, activity: @escaping CoachActivityHandler) async -> CoachResult<CoachTurn> {
        if let safety = SafetyReplies.turn(for: request.text) {
            return CoachResult(value: safety, source: .rules, task: .coachChat, promptVersion: 1, attempts: [])
        }
        activity(.readingPlan)
        if latency > .zero { try? await Task.sleep(for: latency / 2) }
        guard let profile = await request.data.profile(), let block = await request.data.block() else {
            return CoachResult(value: CoachTurn.unanswered, source: .rules, task: .answerQuestion, promptVersion: 1, attempts: attempts)
        }
        let chat = CoachChatRequest(text: request.text, today: request.today, profile: profile, block: block, recent: [], history: request.history, calendar: request.calendar)
        let reply = await self.chat(chat)
        activity(.writing)
        if latency > .zero { try? await Task.sleep(for: latency / 2) }
        switch reply.value {
        case .answer(let text):
            return CoachResult(value: CoachTurn(text: text), source: source, task: .answerQuestion, promptVersion: 1, attempts: attempts)
        case .edit(let edit):
            activity(.checkingChange)
            let text = "Done. The rules checked it and your plan is updated."
            return CoachResult(value: CoachTurn(text: text, edit: edit), source: source, task: .coachChat, promptVersion: 1, attempts: attempts)
        }
    }

    func chat(_ request: CoachChatRequest) async -> CoachResult<CoachChatReply> {
        let edit = await interpretPlanEdit(request.planEdit)
        if let value = edit.value {
            return CoachResult(value: .edit(value), source: source, task: .interpretEdit, promptVersion: 1, attempts: attempts)
        }
        if latency > .zero { try? await Task.sleep(for: latency) }
        let answer = "Thursday is easy so your legs are fresh for Saturday's intervals. Easy days build the aerobic base that makes the hard days count."
        return CoachResult(value: .answer(answer), source: source, task: .answerQuestion, promptVersion: 1, attempts: attempts)
    }

    /// Previews and tests always use the iPhone's voice.
    public func speech(for line: String) async -> SpokenAudio? { nil }

    private var attempts: [CoachAttempt] {
        switch source {
        case .onDevice:
            [CoachAttempt(route: .onDevice, outcome: .succeeded, duration: .milliseconds(640))]
        case .cloud(let model):
            [
                CoachAttempt(route: .onDevice, outcome: .skipped(.onDeviceUnavailable(.deviceNotEligible))),
                CoachAttempt(route: .cloud(model: model), outcome: .succeeded, duration: .milliseconds(1180)),
            ]
        case .rules:
            [
                CoachAttempt(route: .onDevice, outcome: .skipped(.onDeviceUnavailable(.appleIntelligenceNotEnabled))),
                CoachAttempt(route: .cloud(model: "gemini-3.5-flash-lite"), outcome: .skipped(.offline)),
            ]
        }
    }
}
