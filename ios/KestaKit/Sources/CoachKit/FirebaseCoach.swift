import FirebaseAILogic
import Foundation
import FoundationModels
import Synchronization
import TrainingKit
import os

/// Live inputs the coach reads on every request. The app supplies them.
public struct CoachEnvironment: Sendable {
    public var configuration: @Sendable () async -> CoachConfiguration
    public var isForeground: @Sendable () async -> Bool
    public var isOnline: @Sendable () async -> Bool

    public init(
        configuration: @escaping @Sendable () async -> CoachConfiguration,
        isForeground: @escaping @Sendable () async -> Bool,
        isOnline: @escaping @Sendable () async -> Bool
    ) {
        self.configuration = configuration
        self.isForeground = isForeground
        self.isOnline = isOnline
    }
}

/// The production coach: Apple's on-device model and Gemini through Firebase AI Logic, both run
/// through Apple's `LanguageModelSession`, chosen per request by `HybridRouter`.
///
/// This is the only type that talks to models (docs/ARCHITECTURE.md §2).
public final class FirebaseCoach: Coach {
    private let ai: FirebaseAI
    private let environment: CoachEnvironment
    private let router = HybridRouter()
    private let logger = Logger(subsystem: "app.kesta", category: "Coach")
    /// Token counts of each prompt's fixed parts (instructions and output schema), keyed by task
    /// and prompt version. They never change for a version, so they're measured once.
    private let fixedTokenCounts = Mutex<[String: Int]>([:])

    /// - Parameter ai: a `FirebaseAI` instance. Create it after `FirebaseApp.configure()`.
    public init(ai: FirebaseAI, environment: CoachEnvironment) {
        self.ai = ai
        self.environment = environment
    }

    /// The on-device model's availability right now. Observable: SwiftUI views that read it
    /// update when Apple Intelligence is turned on or the model finishes downloading.
    public static var onDeviceStatus: RoutingConditions.OnDeviceStatus {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(let reason): .unavailable(unavailability(reason))
        }
    }

    @concurrent public func prewarm() async {
        guard Self.onDeviceStatus == .available else { return }
        LanguageModelSession(model: SystemLanguageModel.default, instructions: Instructions(PromptLibrary.coachRole))
            .prewarm()
        logger.info("Prewarmed the on-device model")
    }

    public func connectionCheck() async -> CoachResult<CoachGreeting> {
        await run(
            PromptLibrary.connectionCheck,
            generating: GreetingOutput.self,
            validate: { output in
                CopyRules.validatedLine(output.line, maxWords: 12, allowsDigits: false).map(CoachGreeting.init)
            },
            fallback: CoachGreeting(line: CoachTemplates.greeting)
        )
    }

    public func outlineBlock(for frame: PlanFrame) async -> CoachResult<BlockOutline> {
        await run(
            PromptLibrary.outlineBlock(frame),
            generating: BlockOutlineOutput.self,
            validate: { output in
                let slots = output.hardSlots.map { SlotGuidance(base: $0.base.archetype, build: $0.build.archetype, peak: $0.peak.archetype) }
                return BlockOutline.validated(slots: slots, easyGrowth: output.easyGrowth.progression, fit: output.fit, frame: frame)
            },
            fallback: BlockOutline.rulesOnly(frame: frame)
        )
    }

    public func phraseAdaptation(_ context: AdaptationContext) async -> CoachResult<String> {
        await run(
            PromptLibrary.adaptInSession(context),
            generating: SpokenLineOutput.self,
            validate: { SessionTemplates.validated($0) },
            fallback: SessionTemplates.adaptation(context)
        )
    }

    public func debriefNote(_ context: DebriefContext) async -> CoachResult<String> {
        // After pain or feeling unwell the note is a safety note, so code writes it.
        if let safety = SafetyReplies.debrief(for: context.adaptations) {
            return CoachResult(value: safety, source: .rules, task: .debrief, promptVersion: 0, attempts: [])
        }
        return await run(
            PromptLibrary.debrief(context),
            generating: DebriefNoteOutput.self,
            validate: { SessionTemplates.validated($0, context: context) },
            fallback: SessionTemplates.debrief(context)
        )
    }

    public func respondMidSession(_ request: MidSessionRequest) async -> CoachResult<MidSessionResponse> {
        // Danger, pain and plain controls never wait on a model, or reach one.
        if let immediate = MidSessionResponse.immediate(for: request) {
            return CoachResult(value: immediate, source: .rules, task: .midSession, promptVersion: 0, attempts: [])
        }
        let result = await run(
            PromptLibrary.midSession(request),
            generating: MidSessionOutput.self,
            validate: { output -> MidSessionOutput? in output },
            fallback: nil
        )
        let response = MidSessionRules.response(for: result.value, request: request)
        return CoachResult(
            value: response,
            source: response.isSafetyReply ? .rules : result.source,
            task: .midSession,
            promptVersion: result.promptVersion,
            attempts: result.attempts
        )
    }

    /// The longest the Coach tab waits for an answer, whichever models are tried.
    private static let converseBudget: Duration = .seconds(45)
    /// Gemini's share of it, so the on-device model still has time to answer.
    private static let agentBudget: Duration = .seconds(28)

    /// Safety replies from code first. Then Gemini as an agent with tools when the route allows
    /// the cloud and there's signal; the on-device path otherwise, or when the agent fails or its
    /// answer breaks the rules. Always answers within `converseBudget`.
    public func converse(_ request: CoachConversationRequest, activity: @escaping CoachActivityHandler) async -> CoachResult<CoachTurn> {
        if let safety = SafetyReplies.turn(for: request.text) {
            return CoachResult(value: safety, source: .rules, task: .coachChat, promptVersion: PromptLibrary.coachAgentVersion, attempts: [])
        }
        do {
            return try await withDeadline(Self.converseBudget) {
                await self.answer(request, activity: activity)
            }
        } catch {
            // Out of time, or the athlete stopped it: the work was cancelled with it.
            logger.notice("coachChat ended without an answer: \(String(describing: Self.fallbackReason(for: error)), privacy: .public)")
            return unanswered([])
        }
    }

    private func unanswered(_ attempts: [CoachAttempt]) -> CoachResult<CoachTurn> {
        CoachResult(value: .unanswered, source: .rules, task: .coachChat, promptVersion: PromptLibrary.coachAgentVersion, attempts: attempts)
    }

    private func answer(_ request: CoachConversationRequest, activity: @escaping CoachActivityHandler) async -> CoachResult<CoachTurn> {
        let configuration = await environment.configuration()
        let mode = configuration.mode(for: .coachChat)
        let model = configuration.cloudModel(for: .coachChat)
        var attempts: [CoachAttempt] = []
        let online = await environment.isOnline()
        if mode != .onDeviceOnly, online {
            let clock = ContinuousClock()
            let start = clock.now
            do {
                let turn = try await agentTurn(request, model: model, activity: activity)
                attempts.append(CoachAttempt(route: .cloud(model: model), outcome: turn == nil ? .failed(.rejectedByRules) : .succeeded, duration: clock.now - start))
                if let turn {
                    logger.info("coachChat answered by Gemini with tools")
                    return CoachResult(value: turn, source: .cloud(model: model), task: .coachChat, promptVersion: PromptLibrary.coachAgentVersion, attempts: attempts)
                }
            } catch {
                if Task.isCancelled { return unanswered(attempts) }
                let reason = Self.fallbackReason(for: error)
                attempts.append(CoachAttempt(route: .cloud(model: model), outcome: .failed(reason), duration: clock.now - start))
                logger.notice("coachChat failed on Gemini: \(String(describing: reason), privacy: .public)")
            }
        } else if mode != .onDeviceOnly {
            attempts.append(CoachAttempt(route: .cloud(model: model), outcome: .skipped(.offline)))
        }
        guard mode != .cloudOnly else { return unanswered(attempts) }
        let result = await converseOnDevice(request, activity: activity)
        return CoachResult(value: result.value, source: result.source, task: result.task, promptVersion: result.promptVersion, attempts: attempts + result.attempts)
    }

    /// One agent turn on Gemini: tools for reading and proposing, then a reply checked against
    /// what the tools returned. `nil` when the reply breaks the rules. A change the rules
    /// accepted always survives: if the words fail, code describes it instead.
    private func agentTurn(_ request: CoachConversationRequest, model name: String, activity: @escaping CoachActivityHandler) async throws -> CoachTurn? {
        let dates = CoachDates(calendar: request.calendar, today: request.today)
        let ledger = CoachTurnLedger()
        let data = request.data
        let tools: [any Tool] = [
            ProfileTool(data: data, ledger: ledger, activity: activity),
            PlanTool(data: data, dates: dates, ledger: ledger, activity: activity),
            HistoryTool(data: data, dates: dates, ledger: ledger, activity: activity),
            FitnessTool(data: data, dates: dates, ledger: ledger, activity: activity),
            ProposeChangeTool(data: data, dates: dates, ledger: ledger, activity: activity),
        ]
        let instructions = PromptLibrary.coachAgentInstructions(dates: dates)
        // The profile and the next three weeks go in the prompt, read by the same tools, so most
        // turns need one round trip instead of three. The tools stay for anything further.
        let today = request.calendar.startOfDay(for: request.today)
        let horizon = request.calendar.date(byAdding: .day, value: 20, to: today) ?? today
        let profileFacts = try await ProfileTool(data: data, ledger: ledger, activity: activity).call(arguments: .init())
        let planFacts = try await PlanTool(data: data, dates: dates, ledger: ledger, activity: activity)
            .call(arguments: .init(from: dates.isoDay(today), to: dates.isoDay(horizon)))
        let prompt = """
            The athlete's profile:
            \(profileFacts)

            Their plan for the next three weeks:
            \(planFacts)

            """ + PromptLibrary.coachAgentPrompt(request)
        let ai = self.ai
        let session = LanguageModelSession(model: ai.geminiLanguageModel(name: name), tools: tools, instructions: Instructions(instructions))
        // No reasoning level: with tools, Gemini rejects it (tested 2026-11-30), and its default
        // thinking reads the tool results well.
        let reply: String?
        do {
            let response = try await withDeadline(Self.agentBudget) {
                try await session.respond(to: prompt)
            }
            activity(.writing)
            reply = CoachAgentReplies.validated(response.content, facts: ledger.facts(dates: dates))
        } catch {
            guard !Task.isCancelled, ledger.edit != nil else { throw error }
            reply = nil
        }
        let edit = ledger.edit
        if let reply { return CoachTurn(text: reply, edit: edit) }
        guard let edit, case .success(let result) = await data.preview(edit, today: request.today) else { return nil }
        return CoachTurn(text: CoachEditSummary.text(for: result, edit: edit, calendar: request.calendar), edit: edit)
    }

    /// The Coach tab without Gemini: the two-step on-device path over the same facts. It never
    /// goes back to the cloud, so one message costs at most one Gemini turn.
    func converseOnDevice(_ request: CoachConversationRequest, activity: @escaping CoachActivityHandler) async -> CoachResult<CoachTurn> {
        activity(.readingProfile)
        guard let profile = await request.data.profile(), let block = await request.data.block() else {
            return CoachResult(value: CoachTurn.unanswered, source: .rules, task: .answerQuestion, promptVersion: 1, attempts: [])
        }
        activity(.readingPlan)
        activity(.readingHistory)
        let recent = await request.data.recentSessions(limit: 3)
        let chat = CoachChatRequest(text: request.text, today: request.today, profile: profile, block: block, recent: recent, history: request.history, calendar: request.calendar)
        let reply = await self.chat(chat)
        switch reply.value {
        case .answer(let text):
            return CoachResult(value: CoachTurn(text: text, isUnanswered: reply.source == .rules), source: reply.source, task: reply.task, promptVersion: reply.promptVersion, attempts: reply.attempts)
        case .edit(let edit):
            activity(.checkingChange)
            let text: String
            switch await request.data.preview(edit, today: request.today) {
            case .success(let result):
                text = CoachEditSummary.text(for: result, edit: edit, calendar: request.calendar)
            case .failure(let refusal):
                return CoachResult(value: CoachTurn(text: CoachEditSummary.text(for: refusal)), source: reply.source, task: reply.task, promptVersion: reply.promptVersion, attempts: reply.attempts)
            }
            return CoachResult(value: CoachTurn(text: text, edit: edit), source: reply.source, task: reply.task, promptVersion: reply.promptVersion, attempts: reply.attempts)
        }
    }

    /// The on-device path for the Coach tab: two small steps (what kind of message, then its
    /// details) that fit the on-device context, answering from a compact set of facts.
    func chat(_ request: CoachChatRequest) async -> CoachResult<CoachChatReply> {
        let edit = await interpretPlanEdit(request.planEdit, mode: .onDeviceOnly)
        if let value = edit.value {
            return CoachResult(value: .edit(value), source: edit.source, task: .interpretEdit, promptVersion: edit.promptVersion, attempts: edit.attempts)
        }
        let prompt = PromptLibrary.answerQuestion(request)
        let facts = CoachFacts(text: PromptLibrary.chatFacts(request))
        return await run(
            prompt,
            generating: CoachAnswerOutput.self,
            mode: .onDeviceOnly,
            validate: { CoachAnswers.validated($0, facts: facts).map(CoachChatReply.answer) },
            fallback: .answer(CoachAnswers.fallback)
        )
    }

    public func interpretPlanEdit(_ request: PlanEditRequest) async -> CoachResult<PlanEdit?> {
        await interpretPlanEdit(request, mode: nil)
    }

    private func interpretPlanEdit(_ request: PlanEditRequest, mode: InferenceMode?) async -> CoachResult<PlanEdit?> {
        // Two small steps read better on device than one wide form: the kind, then its details.
        let kind = await run(
            PromptLibrary.interpretEditKind(request),
            generating: PlanEditKindChoice.self,
            mode: mode,
            validate: { $0.kind },
            fallback: PlanEditKindOutput.unclear
        )
        func answer(_ edit: PlanEdit?) -> CoachResult<PlanEdit?> {
            CoachResult(value: edit, source: kind.source, task: .interpretEdit, promptVersion: kind.promptVersion, attempts: kind.attempts)
        }
        let prompt = PromptLibrary.interpretEditDetails(request, kind: kind.value)
        switch kind.value {
        case .unclear, .question:
            return answer(nil)
        case .addMachines, .removeMachines:
            return await details(prompt, MachinesOutput.self, kind: kind.value, request: request, mode: mode)
        case .swapMachine:
            return await details(prompt, SwapOutput.self, kind: kind.value, request: request, mode: mode)
        case .moveSession:
            return await details(prompt, MoveOutput.self, kind: kind.value, request: request, mode: mode)
        case .away:
            return await details(prompt, AwayOutput.self, kind: kind.value, request: request, mode: mode)
        case .trainingDays, .longDay:
            return await details(prompt, DaysOutput.self, kind: kind.value, request: request, mode: mode)
        case .daysPerWeek, .longestSession:
            return await details(prompt, NumberOutput.self, kind: kind.value, request: request, mode: mode)
        }
    }

    private func details<Output: Generable & Sendable>(_ prompt: CoachPrompt, _ type: Output.Type, kind: PlanEditKindOutput, request: PlanEditRequest, mode: InferenceMode?) async -> CoachResult<PlanEdit?> {
        await run(
            prompt,
            generating: type,
            mode: mode,
            validate: { output -> PlanEdit?? in PlanEditInterpreter.edit(kind: kind, details: output, request: request).map { .some($0) } },
            fallback: nil
        )
    }

    public func speech(for line: String) async -> SpokenAudio? {
        let configuration = await environment.configuration()
        // The cloud voice follows the same cost rule as every other cloud call: never when the
        // developer route is on-device, and never offline.
        guard !configuration.speechModel.isEmpty,
              configuration.routingOverride != .forceOnDevice,
              await environment.isOnline()
        else { return nil }
        let model = ai.generativeModel(
            modelName: configuration.speechModel,
            generationConfig: GenerationConfig(
                responseModalities: [.audio],
                speechConfig: SpeechConfig(voiceName: configuration.speechVoice, languageCode: "en-US")
            )
        )
        let prompt = TextPart(line, speechMetadata: SpeechMetadata(style: Self.cueStyle))
        do {
            let response = try await withDeadline(.seconds(12)) {
                try await model.generateContent([ModelContent(parts: [prompt])])
            }
            guard let audio = response.inlineDataParts.first(where: { $0.mimeType.contains("wav") || $0.mimeType.contains("audio") }) else { return nil }
            return SpokenAudio(wav: audio.data, voice: "\(configuration.speechModel)/\(configuration.speechVoice)")
        } catch {
            logger.notice("Speech failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    /// How the coach sounds: calm, clear and brief, like a coach beside you mid-rep.
    static let cueStyle = "a calm, clear interval coach speaking briefly to an athlete mid-workout; steady pace, no hype"

    // MARK: - Routing and execution

    /// - Parameter override: how this request may use the models, in place of the configured
    ///   mode. The fallbacks of a cloud turn pass `.onDeviceOnly`.
    private func run<Output: Generable & Sendable, Value: Sendable>(
        _ prompt: CoachPrompt,
        generating outputType: Output.Type,
        mode override: InferenceMode? = nil,
        validate: @Sendable (Output) -> Value?,
        fallback: @autoclosure () -> Value
    ) async -> CoachResult<Value> {
        let configuration = await environment.configuration()
        let mode = override ?? configuration.mode(for: prompt.task)
        let cloudModel = configuration.cloudModel(for: prompt.task)
        var conditions = RoutingConditions(
            onDevice: Self.onDeviceStatus,
            onDeviceTokenEstimate: nil,
            onDeviceContextSize: SystemLanguageModel.default.contextSize,
            isForeground: await environment.isForeground(),
            isOnline: await environment.isOnline()
        )
        var plan = router.plan(mode: mode, cloudModel: cloudModel, conditions: conditions)
        // Measure the prompt only when on-device is the first model tried, so a request that
        // can't fit goes straight to the next route. When on-device is only the fallback, the
        // measurement would delay the first model; its own context error covers that case.
        if !prompt.fitsOnDevice, plan.first(where: { if case .attempt = $0 { true } else { false } }) == .attempt(.onDevice) {
            conditions.onDeviceTokenEstimate = await onDeviceTokenEstimate(for: prompt, outputType: outputType, budget: measurementBudget(for: prompt.task, configuration: configuration))
            plan = router.plan(mode: mode, cloudModel: cloudModel, conditions: conditions)
        }

        var attempts: [CoachAttempt] = []
        for decision in plan {
            guard case .attempt(let route) = decision else {
                if case .skip(let route, let reason) = decision {
                    attempts.append(CoachAttempt(route: route, outcome: .skipped(reason)))
                }
                continue
            }
            let clock = ContinuousClock()
            let start = clock.now
            do {
                let output = try await generate(prompt, outputType, on: route, timeout: timeout(for: prompt.task, route: route, configuration: configuration))
                let duration = clock.now - start
                if let value = validate(output) {
                    attempts.append(CoachAttempt(route: route, outcome: .succeeded, duration: duration))
                    logger.info("\(prompt.task.rawValue, privacy: .public) answered by \(String(describing: route), privacy: .public)")
                    return CoachResult(value: value, source: CoachSource(route), task: prompt.task, promptVersion: prompt.version, attempts: attempts)
                }
                attempts.append(CoachAttempt(route: route, outcome: .failed(.rejectedByRules), duration: duration))
            } catch {
                // The caller went away: stop here instead of trying the next model.
                if Task.isCancelled {
                    attempts.append(CoachAttempt(route: route, outcome: .failed(.cancelled), duration: clock.now - start))
                    return CoachResult(value: fallback(), source: .rules, task: prompt.task, promptVersion: prompt.version, attempts: attempts)
                }
                let reason = Self.fallbackReason(for: error)
                attempts.append(CoachAttempt(route: route, outcome: .failed(reason), duration: clock.now - start))
                logger.notice("\(prompt.task.rawValue, privacy: .public) failed on \(String(describing: route), privacy: .public): \(String(describing: reason), privacy: .public)")
            }
        }
        logger.notice("\(prompt.task.rawValue, privacy: .public) fell back to rules")
        return CoachResult(value: fallback(), source: .rules, task: prompt.task, promptVersion: prompt.version, attempts: attempts)
    }

    /// The prompt's size on the on-device tokenizer, plus response headroom. `nil` if it can't be
    /// measured in time; the router then lets on-device try, and a context error falls back.
    private func onDeviceTokenEstimate<Output: Generable>(for prompt: CoachPrompt, outputType: Output.Type, budget: Duration) async -> Int? {
        let key = "\(prompt.task.rawValue).\(prompt.version)"
        let cachedFixed = fixedTokenCounts.withLock { $0[key] }
        let instructions = prompt.instructions
        let text = prompt.text
        do {
            let (fixed, variable) = try await withDeadline(budget) {
                let model = SystemLanguageModel.default
                let fixed: Int = if let cachedFixed {
                    cachedFixed
                } else {
                    try await model.tokenCount(for: Instructions(instructions)) + model.tokenCount(for: Output.generationSchema)
                }
                return (fixed, try await model.tokenCount(for: text))
            }
            fixedTokenCounts.withLock { $0[key] = fixed }
            return fixed + variable + prompt.maximumResponseTokens
        } catch {
            logger.notice("Token count unavailable: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    private func generate<Output: Generable & Sendable>(
        _ prompt: CoachPrompt,
        _ outputType: Output.Type,
        on route: ModelRoute,
        timeout: Duration
    ) async throws -> Output {
        let ai = self.ai
        return try await withDeadline(timeout) {
            // A fresh single-turn session per attempt (docs/ARCHITECTURE.md §4.3).
            switch route {
            case .onDevice:
                let options = GenerationOptions(samplingMode: prompt.greedy ? .greedy : nil, maximumResponseTokens: prompt.maximumResponseTokens)
                let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: Instructions(prompt.instructions))
                return try await session.respond(to: prompt.text, generating: Output.self, options: options).content
            case .cloud(let name):
                // Gemini 3.6 and later ignore sampling settings, and Gemini 4 rejects some values,
                // so the cloud gets no sampling mode. No token cap either: on Gemini it would cap
                // thinking as well as the answer, and Firebase doesn't apply it from Apple's API yet.
                let options = GenerationOptions()
                let instructions = [prompt.instructions, prompt.cloudExamples].compactMap(\.self).joined(separator: "\n\n")
                let session = LanguageModelSession(model: ai.geminiLanguageModel(name: name), instructions: Instructions(instructions))
                let context = ContextOptions(includeSchemaInPrompt: true, reasoningLevel: prompt.cloudReasoning.map(Self.reasoningLevel))
                return try await session.respond(to: prompt.text, generating: Output.self, options: options, contextOptions: context).content
            }
        }
    }

    private func timeout(for task: CoachTask, route: ModelRoute, configuration: CoachConfiguration) -> Duration {
        switch (task, route) {
        case (.adaptInSession, _): configuration.adaptBudget
        // The athlete is mid-rep, waiting: a slow cloud answer hands over to the device.
        case (.midSession, .cloud): .seconds(10)
        case (.midSession, .onDevice): .seconds(10)
        // The first on-device request after launch also loads the model.
        case (_, .onDevice): .seconds(20)
        // The athlete watches the plan being built; a stalled request falls back quickly.
        case (.outlineBlock, .cloud): .seconds(25)
        case (_, .cloud): .seconds(30)
        }
    }

    private func measurementBudget(for task: CoachTask, configuration: CoachConfiguration) -> Duration {
        task == .adaptInSession ? configuration.adaptBudget / 3 : .seconds(2)
    }

    private static func reasoningLevel(_ reasoning: CloudReasoning) -> ContextOptions.ReasoningLevel {
        switch reasoning {
        case .light: .light
        case .moderate: .moderate
        }
    }

    // MARK: - Error mapping

    static func fallbackReason(for error: any Error) -> FallbackReason {
        switch error {
        case is DeadlineExceeded:
            return .timedOut
        case is CancellationError:
            return .cancelled
        case let error as LanguageModelError:
            return fallbackReason(for: error)
        case let error as GeminiLanguageModel.Error:
            return fallbackReason(for: error)
        case is GeneratedContent.ParsingError:
            return .invalidResponse
        case let error as SystemLanguageModel.Error:
            switch error {
            case .assetsUnavailable: return .onDeviceUnavailable(.modelNotReady)
            @unknown default: return .unexpectedError(type: "SystemLanguageModel.Error")
            }
        default:
            return .unexpectedError(type: String(describing: type(of: error)))
        }
    }

    private static func fallbackReason(for error: LanguageModelError) -> FallbackReason {
        switch error {
        case .contextSizeExceeded: .contextSizeExceeded
        case .rateLimited: .rateLimited
        case .guardrailViolation: .guardrailViolation
        case .refusal: .refusal
        case .timeout: .timedOut
        case .unsupportedLanguageOrLocale: .unsupportedLanguage
        case .unsupportedGenerationGuide, .unsupportedCapability, .unsupportedTranscriptContent: .unsupportedRequest
        default: .unexpectedError(type: "LanguageModelError")
        }
    }

    private static func fallbackReason(for error: GeminiLanguageModel.Error) -> FallbackReason {
        switch error {
        case .serviceUnavailable: .serviceUnavailable
        // Firebase maps every URLError, including a cancelled request, to networkFailure.
        // Cancellation is caught before this mapping runs (see `run`).
        case .networkFailure: .networkFailure
        case .modelNotFound: .modelNotFound
        case .apiError: .cloudAPIError
        case .invalidResponse: .invalidResponse
        @unknown default: .unexpectedError(type: "GeminiLanguageModel.Error")
        }
    }

    private static func unavailability(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> OnDeviceUnavailability {
        switch reason {
        case .deviceNotEligible: .deviceNotEligible
        case .appleIntelligenceNotEnabled: .appleIntelligenceNotEnabled
        case .modelNotReady: .modelNotReady
        @unknown default: .unknown
        }
    }
}
