import Foundation
import FoundationModels
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of the session prompts against Apple's on-device model on this Mac. Free and
/// local. Runs only with `KESTA_LIVE_EVAL=1 swift test --filter SessionCoachingEval`.
@Suite("Session coaching eval (on-device, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_EVAL"] == "1"))
struct SessionCoachingEvalTests {
    static let debriefs: [(String, DebriefContext)] = [
        ("4x4 right", DebriefContext(archetype: .norwegian4x4, mode: .indoorBike, rating: .right, plannedReps: 4, completedReps: 4, repSeconds: 240, adaptations: [], endedEarly: false, adjustment: .asPlanned)),
        ("long, adapted", DebriefContext(archetype: .longIntervals, mode: .rower, rating: .right, plannedReps: 3, completedReps: 3, repSeconds: 180, adaptations: [.heartRateHigh], endedEarly: false, adjustment: .fewerReps(from: 4, to: 3))),
        ("30/30 too hard", DebriefContext(archetype: .shortIntervals, mode: .treadmill, rating: .tooHard, plannedReps: 20, completedReps: 14, repSeconds: 30, adaptations: [.tooHard], endedEarly: true, adjustment: .fewerReps(from: 10, to: 9))),
        ("easy run", DebriefContext(archetype: .easyAerobic, mode: .outdoorRun, rating: .easy, plannedReps: 1, completedReps: 1, adaptations: [], endedEarly: false, adjustment: .asPlanned)),
        ("4x4 hard", DebriefContext(archetype: .norwegian4x4, mode: .outdoorRun, rating: .hard, plannedReps: 4, completedReps: 4, repSeconds: 240, adaptations: [], endedEarly: false, adjustment: .repeatSession)),
    ]

    static let adaptations: [(String, AdaptationContext)] = [
        ("high HR, 2 left", AdaptationContext(trigger: .heartRateHigh, change: .shortenReps(percent: 25), mode: .indoorBike, repsLeft: 2)),
        ("slow recovery", AdaptationContext(trigger: .slowRecovery, change: .extendRecovery(seconds: 30), mode: .rower, repsLeft: 2)),
        ("too hard, rest", AdaptationContext(trigger: .tooHard, change: .extendRecovery(seconds: 60), mode: .treadmill, repsLeft: 6)),
        ("too hard, shorter, 1 left", AdaptationContext(trigger: .tooHard, change: .shortenReps(percent: 25), mode: .outdoorRun, repsLeft: 1)),
    ]

    static func respond<Output: Generable>(_ prompt: CoachPrompt, _ type: Output.Type) async throws -> (Output, Duration) {
        let model = SystemLanguageModel.default
        try #require(model.isAvailable, "On-device model unavailable")
        let session = LanguageModelSession(model: model, instructions: Instructions(prompt.instructions))
        let clock = ContinuousClock()
        let start = clock.now
        let output = try await session.respond(to: prompt.text, generating: type, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: prompt.maximumResponseTokens)).content
        return (output, clock.now - start)
    }

    @Test("Debrief notes", arguments: debriefs)
    func debrief(_ name: String, _ context: DebriefContext) async throws {
        let (output, elapsed) = try await Self.respond(PromptLibrary.debrief(context), DebriefNoteOutput.self)
        let note = SessionTemplates.validated(output, context: context)
        print("── debrief \(name) [\(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))]\n  today: \(output.today)\n  next: \(output.next)\n  \(note == nil ? "REJECTED" : "ok")")
        #expect(note != nil)
    }

    @Test("Adaptation lines", arguments: adaptations)
    func adaptation(_ name: String, _ context: AdaptationContext) async throws {
        let (output, elapsed) = try await Self.respond(PromptLibrary.adaptInSession(context), SpokenLineOutput.self)
        let line = SessionTemplates.validated(output)
        print("── adapt \(name) [\(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))]\n  line: \(output.line)\n  \(line == nil ? "REJECTED" : "ok")")
        #expect(line != nil)
    }
}
