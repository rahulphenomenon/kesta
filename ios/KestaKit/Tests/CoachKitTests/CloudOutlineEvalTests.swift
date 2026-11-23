import FirebaseAILogic
import FirebaseAppCheck
import FirebaseCore
import Foundation
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of the block-outline prompt against Gemini, through the production
/// `FirebaseCoach` with the route forced to the cloud. Each athlete is ONE Gemini request, so it
/// never runs by default. Run it only with the user's OK:
///
///     KESTA_LIVE_CLOUD_EVAL=1 KESTA_FIREBASE_PLIST=<path to GoogleService-Info.plist> \
///     FIRAAppCheckDebugToken=<registered debug token> swift test --filter CloudOutlineEval
///
/// `KESTA_EVAL_ONLY` limits the run to athletes whose name contains it.
@Suite("Outline eval (cloud, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_CLOUD_EVAL"] == "1"))
struct CloudOutlineEvalTests {
    static let coach: FirebaseCoach? = {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["KESTA_FIREBASE_PLIST"], let options = FirebaseOptions(contentsOfFile: path) else { return nil }
        if FirebaseApp.app() == nil {
            AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
            FirebaseApp.configure(options: options)
        }
        let configuration = CoachConfiguration(cloudModel: "gemini-4-hydrogen", fastCloudModel: "gemini-3.5-flash-lite", routingOverride: .forceCloud)
        return FirebaseCoach(
            ai: FirebaseAI.firebaseAI(backend: .googleAI(), useLimitedUseAppCheckTokens: true),
            environment: CoachEnvironment(configuration: { configuration }, isForeground: { true }, isOnline: { true })
        )
    }()

    static var athletes: [(String, PlanFrame)] {
        let only = ProcessInfo.processInfo.environment["KESTA_EVAL_ONLY"]
        return OutlineEvalTests.frames.filter { only == nil || $0.0.contains(only!) }
    }

    @Test("Gemini outlines each athlete", arguments: athletes)
    func outline(_ name: String, _ frame: PlanFrame) async throws {
        let coach = try #require(Self.coach, "Set KESTA_FIREBASE_PLIST")
        let result = await coach.outlineBlock(for: frame)
        let attempt = result.attempts.last
        print("""
            ── \(name) [\(result.source), \(attempt.map { $0.duration.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))) } ?? "-"), outcome \(attempt.map { String(describing: $0.outcome) } ?? "-")]
              reason: \(result.value.reason)
              slots: \(result.value.guidance?.hardSlots.map { "\($0.base)/\($0.build)/\($0.peak)" } ?? [])
              replaced: \(result.value.replacedChoices), attempts: \(result.attempts.map { "\($0.route): \($0.outcome)" })
            """)
        #expect(result.source != .rules)
    }
}
