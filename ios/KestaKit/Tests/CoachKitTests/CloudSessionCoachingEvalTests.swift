import Foundation
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of the debrief prompt against Gemini (adaptation lines are on-device only), through the production `FirebaseCoach`
/// with the route forced to the cloud. Each case is ONE Gemini request. Run only with the
/// user's OK, with the same environment as `CloudOutlineEvalTests`.
@Suite("Session coaching eval (cloud, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_CLOUD_EVAL"] == "1"))
struct CloudSessionCoachingEvalTests {
    @Test("Gemini debrief notes", arguments: SessionCoachingEvalTests.debriefs)
    func debrief(_ name: String, _ context: DebriefContext) async throws {
        let coach = try #require(CloudOutlineEvalTests.coach, "Set KESTA_FIREBASE_PLIST")
        let result = await coach.debriefNote(context)
        print("── cloud debrief \(name) [\(result.source)]\n  \(result.value)\n  attempts: \(result.attempts.map { "\($0.route): \($0.outcome) \($0.duration.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))" })")
        #expect(result.source != .rules)
    }
}
