import Foundation
import FoundationModels
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of the block-outline prompt against Apple's on-device model on this Mac. Free
/// and local; never calls the cloud. Runs only with `KESTA_LIVE_EVAL=1 swift test --filter OutlineEval`.
@Suite("Outline eval (on-device, manual)", .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_EVAL"] == "1"))
struct OutlineEvalTests {
    static func frame(_ name: String, sessions: Int, minutes: Int, effort: UsualEffort, goal: TrainingGoal, mode: CardioMode, health: HealthScreen = HealthScreen()) -> (String, PlanFrame) {
        let profile = AthleteProfile(
            goal: goal,
            modes: [mode],
            current: CurrentTraining(sessionsPerWeek: sessions, typicalMinutes: minutes, usualEffort: effort),
            birthYear: 1988,
            sex: .male,
            weightKg: 75,
            heightCm: 180,
            availability: Availability(weekdays: [2, 3, 5, 7], maxSessionMinutes: 60),
            health: health,
            eventDate: goal == .trainForEvent ? BlockOutlineTests.start.addingTimeInterval(63 * 86_400) : nil
        )
        return (name, RuleBasedPlanner(calendar: BlockOutlineTests.calendar).frame(for: profile, startingOn: BlockOutlineTests.start))
    }

    static let frames: [(String, PlanFrame)] = [
        frame("beginner, get fitter", sessions: 0, minutes: 0, effort: .easy, goal: .getFitter, mode: .treadmill),
        frame("intermediate, get fitter", sessions: 3, minutes: 45, effort: .moderate, goal: .getFitter, mode: .indoorBike),
        frame("advanced, event in 9 weeks", sessions: 5, minutes: 60, effort: .hard, goal: .trainForEvent, mode: .outdoorRun),
        frame("intermediate, coming back", sessions: 4, minutes: 60, effort: .hard, goal: .comeBack, mode: .rower),
        frame("health-capped", sessions: 3, minutes: 45, effort: .moderate, goal: .getFitter, mode: .elliptical, health: HealthScreen(injury: true)),
    ]

    @Test("Each athlete gets a valid outline", arguments: frames)
    func outline(_ name: String, _ frame: PlanFrame) async throws {
        let prompt = PromptLibrary.outlineBlock(frame)
        let model = SystemLanguageModel.default
        try #require(model.isAvailable, "On-device model unavailable")
        let session = LanguageModelSession(model: model, instructions: Instructions(prompt.instructions))
        let clock = ContinuousClock()
        let start = clock.now
        let output = try await session.respond(
            to: prompt.text,
            generating: BlockOutlineOutput.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: prompt.maximumResponseTokens)
        ).content
        let elapsed = clock.now - start
        let slots = output.hardSlots.map { SlotGuidance(base: $0.base.archetype, build: $0.build.archetype, peak: $0.peak.archetype) }
        let outline = BlockOutline.validated(slots: slots, easyGrowth: output.easyGrowth.progression, fit: output.fit, frame: frame)
        let tokens = try await model.tokenCount(for: Instructions(prompt.instructions)) + model.tokenCount(for: prompt.text) + model.tokenCount(for: BlockOutlineOutput.generationSchema)
        print("""
            ── \(name) [\(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))), \(tokens) prompt tokens, context \(model.contextSize)]
              fit: \(output.fit)\n  reason: \(outline.reason)
              slots: \(output.hardSlots.map { "\($0.base.rawValue)/\($0.build.rawValue)/\($0.peak.rawValue)" }) easy: \(output.easyGrowth.rawValue)
              replaced: \(outline.replacedChoices)
            """)
        #expect(outline.guidance?.hardSlots.count == frame.hardSessionsPerWeek)
    }
}
