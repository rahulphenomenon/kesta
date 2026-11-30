import Foundation
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of the Coach tab agent on Gemini with tools, through the production
/// `FirebaseCoach` with the route forced to the cloud. Each case is a few Gemini requests (one
/// per tool round trip). Run only with the user's OK, with the same environment as
/// `CloudOutlineEvalTests`, plus `KESTA_EVAL_ONLY` to pick cases.
@Suite("Coach agent eval (cloud, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_CLOUD_EVAL"] == "1"))
struct CloudCoachAgentEvalTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Monday 23 November 2026; the plan started then.
    static let start = Date(timeIntervalSince1970: 1_795_392_000)
    /// Monday 30 November 2026.
    static let today = start.addingTimeInterval(7 * 86_400)

    struct Fixture: CoachDataSource {
        let profile: AthleteProfile
        let block: TrainingBlock

        func profile() async -> AthleteProfile? { profile }
        func block() async -> TrainingBlock? { block }
        func recentSessions(limit: Int) async -> [SessionRecord] { [] }
        func fitnessEstimates() async -> [FitnessEstimate] { [block.startingFitness] }
        func preview(_ edit: PlanEdit, today: Date) async -> Result<PlanEditResult, PlanEditRefusal> {
            RuleBasedPlanner(calendar: CloudCoachAgentEvalTests.calendar).apply(edit, to: block, profile: profile, today: today)
        }
    }

    static var fixture: Fixture {
        let profile = AthleteProfile(
            goal: .getFitter, modes: [.outdoorRun, .indoorBike],
            current: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate),
            birthYear: 1990, sex: .male, weightKg: 75, heightCm: 180,
            availability: Availability(weekdays: [2, 3, 4, 5, 6, 7, 1], maxSessionMinutes: 60, sessionsPerWeek: 4, longDay: 7),
            health: HealthScreen()
        )
        var block = RuleBasedPlanner(calendar: calendar).makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start).block
        for session in block.sessions where session.date < today { block.mutateSession(session.id) { $0.status = .completed } }
        return Fixture(profile: profile, block: block)
    }

    static let cases = [
        "vacation: I'm on vacation next week and can only get a workout in on Wednesday",
        "why: Why is my next session easy?",
    ]

    @Test("Gemini coach turns", arguments: cases)
    func turn(_ entry: String) async throws {
        let only = ProcessInfo.processInfo.environment["KESTA_EVAL_ONLY"]
        guard only == nil || entry.hasPrefix(only!) else { return }
        let coach = try #require(CloudOutlineEvalTests.coach, "Set KESTA_FIREBASE_PLIST")
        let text = String(entry.split(separator: ":", maxSplits: 1)[1]).trimmingCharacters(in: .whitespaces)
        let activities = ActivityLog()
        let request = CoachConversationRequest(text: text, history: [], today: Self.today, calendar: Self.calendar, data: Self.fixture)
        let clock = ContinuousClock()
        let start = clock.now
        let result = await coach.converse(request) { activities.append($0) }
        print("── \(text) [\(result.source), \((clock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))]\n  tools: \(activities.all)\n  reply: \(result.value.text)\n  edit: \(result.value.edit.map { "\($0)" } ?? "none")\n  attempts: \(result.attempts.map { "\($0.route): \($0.outcome)" })")
        #expect(result.source != .rules)
        if entry.hasPrefix("vacation") {
            let wednesday = Self.today.addingTimeInterval(9 * 86_400)
            #expect(result.value.edit == .away(from: Self.today.addingTimeInterval(7 * 86_400), through: Self.today.addingTimeInterval(13 * 86_400), trainOn: [wednesday]))
        }
    }
}

final class ActivityLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CoachActivity] = []
    func append(_ item: CoachActivity) { lock.withLock { items.append(item) } }
    var all: [CoachActivity] { lock.withLock { items } }
}
