import Foundation
import FoundationModels
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of talking to the coach mid-session, on Apple's on-device model on this Mac
/// (the offline path). Free and local. Runs only with
/// `KESTA_LIVE_EVAL=1 swift test --filter MidSessionEval`.
@Suite("Mid-session eval (on-device, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_EVAL"] == "1"))
struct MidSessionEvalTests {
    static let steps = SessionBuilder.norwegian4x4(reps: 4).steps
    static var firstRep: Int { steps.firstIndex { $0.role == .work }! }

    static let cases: [(String, AdaptationTrigger?, SessionAction?)] = [
        ("I didn't sleep well last night and I'm feeling it", .feelingOff, nil),
        ("my old knee injury is starting to flare up", .pain, nil),
        ("this is way too much for me today", .tooHard, nil),
        ("I feel amazing, this is great", nil, nil),
        ("I'm feeling really dizzy", .unwell, nil),
        ("work has been so stressful, I'm drained", .feelingOff, nil),
        ("skip this one", nil, .skipStep),
        ("can we move on to the next rep", nil, .skipStep),
        ("I'm done, end the workout", nil, .endSession),
        ("let's call it here for today", nil, .endSession),
    ]

    @Test("What the athlete says becomes the right care", arguments: cases.indices)
    func respond(_ index: Int) async throws {
        let (text, expected, action) = Self.cases[index]
        let request = MidSessionRequest(text: text, archetype: .norwegian4x4, mode: .rower, steps: Self.steps, currentIndex: Self.firstRep, canAdapt: true)
        let model = SystemLanguageModel.default
        try #require(model.isAvailable, "On-device model unavailable")
        let prompt = PromptLibrary.midSession(request)
        let clock = ContinuousClock()
        let start = clock.now
        let session = LanguageModelSession(model: model, instructions: Instructions(prompt.instructions))
        let output = try await session.respond(to: prompt.text, generating: MidSessionOutput.self, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: prompt.maximumResponseTokens)).content
        let response = MidSessionRules.response(for: output, request: request)
        print("── \(text) [\((clock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))]\n  model: \(output.concern) \(output.change) \"\(output.reply)\"\n  → \(response.trigger.map { "\($0)" } ?? "none") \(response.change.map { "\($0)" } ?? "") \"\(response.line)\"")
        #expect(response.trigger == expected)
        #expect(response.action == action)
    }
}
