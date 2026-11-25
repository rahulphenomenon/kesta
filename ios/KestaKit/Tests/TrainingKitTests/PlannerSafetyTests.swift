import Foundation
import Testing
@testable import TrainingKit

/// The planner's safety and fit guarantees (docs/TRAINING.md §3, §4, §6), checked across
/// athletes of every level.
@Suite("Rule-based planner safety")
struct PlannerSafetyTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Monday, 23 November 2026, 00:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_795_392_000)

    static func profile(
        sessions: Int = 3,
        minutes: Int = 40,
        effort: UsualEffort = .moderate,
        birthYear: Int = 1990,
        weekdays: Set<Int> = [2, 3, 4, 5, 6, 7, 1],
        maxMinutes: Int = 60,
        health: HealthScreen = HealthScreen()
    ) -> AthleteProfile {
        AthleteProfile(
            goal: .getFitter,
            modes: [.treadmill, .outdoorRun],
            current: CurrentTraining(sessionsPerWeek: sessions, typicalMinutes: minutes, usualEffort: effort),
            birthYear: birthYear,
            sex: .female,
            weightKg: 62,
            heightCm: 168,
            availability: Availability(weekdays: weekdays, maxSessionMinutes: maxMinutes),
            health: health
        )
    }

    static let athletes: [AthleteProfile] = [
        profile(sessions: 0, minutes: 0, effort: .easy),
        profile(sessions: 3, minutes: 40, effort: .moderate),
        profile(sessions: 5, minutes: 60, effort: .hard),
        profile(sessions: 5, minutes: 60, effort: .hard, weekdays: [2, 4, 7], maxMinutes: 30),
        profile(sessions: 2, minutes: 30, effort: .moderate, weekdays: [3, 4]),
    ]

    func plan(_ profile: AthleteProfile) -> PlanResult {
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        return planner.makeBlock(for: profile, fitness: .nonExercise(for: profile, on: Self.start), startingOn: Self.start)
    }

    @Test("Sessions fall only on available days, on or after the start", arguments: athletes)
    func availableDays(_ profile: AthleteProfile) {
        let block = plan(profile).block
        #expect(!block.sessions.isEmpty)
        for session in block.sessions {
            #expect(profile.availability.weekdays.contains(Self.calendar.component(.weekday, from: session.date)))
            #expect(session.date >= Self.calendar.startOfDay(for: Self.start))
        }
    }

    @Test("No session is longer than the athlete's longest session", arguments: athletes)
    func sessionLength(_ profile: AthleteProfile) {
        for session in plan(profile).block.sessions {
            #expect(session.structure.totalMinutes <= profile.availability.maxSessionMinutes)
        }
    }

    @Test("Hard sessions are never on consecutive days", arguments: athletes)
    func noBackToBackHard(_ profile: AthleteProfile) {
        let hardDays = plan(profile).block.sessions.filter(\.isHard).map(\.date).sorted()
        for (earlier, later) in zip(hardDays, hardDays.dropFirst()) {
            let gap = Self.calendar.dateComponents([.day], from: earlier, to: later).day ?? 0
            #expect(gap >= 2)
        }
    }

    @Test("Hard sessions always warm up for 8+ minutes and cool down for 5+", arguments: athletes)
    func warmUpAndCoolDown(_ profile: AthleteProfile) {
        for session in plan(profile).block.sessions where session.isHard {
            let steps = session.structure.steps
            let warmUp = steps.prefix { $0.role == .warmUp }.map(\.seconds).reduce(0, +)
            let coolDown = steps.reversed().prefix { $0.role == .coolDown }.map(\.seconds).reduce(0, +)
            #expect(warmUp >= 8 * 60)
            #expect(coolDown >= 5 * 60)
        }
    }

    @Test("Weekly hard minutes rise by at most 15% a week, compounded since the last rise", arguments: athletes)
    func progressionLimit(_ profile: AthleteProfile) {
        // A week with a fitness test is a measurement week: its time counts, but it neither
        // sets nor is checked against the training load.
        let weeks = plan(profile).block.weeks.filter { !$0.isLighter }
        // A test week's load includes the test itself, its hardest work that week.
        var reference = Double(weeks.first?.hardSeconds ?? 0)
        var weeksSince = 0
        for week in weeks.dropFirst() {
            weeksSince += 1
            if week.sessions.contains(where: { $0.benchmark != nil }) { continue }
            let hard = Double(week.trainingHardSeconds)
            if hard > reference {
                #expect(hard <= reference * pow(1.15, Double(weeksSince)) + 1)
                reference = hard
                weeksSince = 0
            }
        }
    }

    @Test("Archetypes never exceed the athlete's effective level", arguments: athletes)
    func levelGates(_ profile: AthleteProfile) {
        let block = plan(profile).block
        for session in block.sessions {
            #expect(session.archetype.minimumLevel <= block.level)
            #expect(session.archetype != .sprintIntervals)
        }
    }

    @Test("Any health-screen flag caps every session at Steady until clearance")
    func healthCap() {
        let flagged = Self.profile(sessions: 5, minutes: 60, effort: .hard, health: HealthScreen(dizziness: true))
        let result = plan(flagged)
        #expect(result.notes.contains(.intensityCappedForHealth))
        #expect(result.block.level == .beginner)
        for session in result.block.sessions {
            #expect(session.structure.peakEffort <= .steady)
        }

        var cleared = flagged
        cleared.health.clearedByDoctor = true
        #expect(plan(cleared).block.sessions.contains { $0.isHard })
    }

    @Test("Over 65s start at the beginner level")
    func ageGate() {
        let older = Self.profile(sessions: 5, minutes: 60, effort: .hard, birthYear: 1955)
        let result = plan(older)
        #expect(result.block.level == .beginner)
        #expect(result.notes.contains(.startedAtBeginnerForSafety))
    }

    @Test("A session cap too short for intervals gives easy days and says why")
    func tooShortForIntervals() {
        let rushed = Self.profile(sessions: 3, minutes: 30, maxMinutes: 20)
        let result = plan(rushed)
        #expect(result.notes.contains(where: { if case .sessionTooShortForIntervals = $0 { true } else { false } }))
        #expect(!result.block.sessions.contains { $0.isHard })
    }

    @Test("The VO2 max target sits 1.5–4 above the start")
    func target() {
        for profile in Self.athletes {
            let block = plan(profile).block
            let gain = block.targetVO2Max - block.startingFitness.vo2Max
            #expect(gain >= 1.45 && gain <= 4.05)
        }
    }
}

extension AthleteProfile: CustomTestStringConvertible {
    public var testDescription: String {
        "\(current.sessionsPerWeek)×\(current.typicalMinutes) min \(current.usualEffort), \(availability.weekdays.count) days, max \(availability.maxSessionMinutes) min"
    }
}

@Suite("Goals shape the plan")
struct GoalTests {
    func plan(_ profile: AthleteProfile) -> TrainingBlock {
        RuleBasedPlanner(calendar: PlannerSafetyTests.calendar)
            .makeBlock(for: profile, fitness: .nonExercise(for: profile, on: PlannerSafetyTests.start), startingOn: PlannerSafetyTests.start)
            .block
    }

    @Test("Coming back from a break starts one level gentler")
    func comeBack() {
        var profile = PlannerSafetyTests.profile(sessions: 3, minutes: 40, effort: .moderate)
        #expect(plan(profile).level == .intermediate)
        profile.goal = .comeBack
        #expect(plan(profile).level == .beginner)
    }

    @Test("An event fits the block to the weeks before it, within 6–12", arguments: [(28, 6), (63, 9), (200, 12)])
    func eventBlock(daysAway: Int, weeks: Int) {
        var profile = PlannerSafetyTests.profile()
        profile.goal = .trainForEvent
        profile.eventDate = PlannerSafetyTests.calendar.date(byAdding: .day, value: daysAway, to: PlannerSafetyTests.start)
        #expect(plan(profile).weeks.count == weeks)
    }
}
