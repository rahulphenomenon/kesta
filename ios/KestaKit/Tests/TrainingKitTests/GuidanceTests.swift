import Foundation
import Testing
@testable import TrainingKit

/// Coach guidance can change the plan but never make it unsafe (docs/ARCHITECTURE.md §1, rule 1).
@Suite("Coach guidance is validated by the rules")
struct GuidanceTests {
    typealias Fixtures = PlannerSafetyTests

    var planner: RuleBasedPlanner { RuleBasedPlanner(calendar: Fixtures.calendar) }

    func plan(_ profile: AthleteProfile, _ guidance: PlanGuidance?) -> PlanResult {
        planner.makeBlock(for: profile, fitness: .nonExercise(for: profile, on: Fixtures.start), startingOn: Fixtures.start, guidance: guidance)
    }

    /// Choices no rule allows, and numbers far outside every range.
    static let hostile: [PlanGuidance] = [
        PlanGuidance(
            hardSlots: Array(repeating: SlotGuidance(base: .sprintIntervals, build: .ronnestad30_15, peak: .benchmark), count: 3),
            easyMinutes: [5, 300, 0, -40, 90, 90, 90, 90, 90, 90, 90, 90]
        ),
        PlanGuidance(
            hardSlots: Array(repeating: SlotGuidance(base: .shortIntervals, build: .easyAerobic, peak: .hills), count: 2),
            easyMinutes: [60, 60, 60, 60, 60, 60, 60, 60, 60, 60, 60, 60]
        ),
        PlanGuidance(hardSlots: [], easyMinutes: []),
    ]

    static let cases: [(AthleteProfile, PlanGuidance)] = Fixtures.athletes.flatMap { athlete in hostile.map { (athlete, $0) } }

    @Test("The rules' own choices reproduce the rule plan exactly", arguments: Fixtures.athletes)
    func defaultsMatch(_ profile: AthleteProfile) {
        let frame = planner.frame(for: profile, startingOn: Fixtures.start)
        let guided = plan(profile, frame.defaults)
        let plain = plan(profile, nil)
        #expect(guided.adjustedChoices == 0)
        #expect(guided.block.sessions.map(\.structure) == plain.block.sessions.map(\.structure))
        #expect(guided.block.sessions.map(\.archetype) == plain.block.sessions.map(\.archetype))
    }

    @Test("Allowed choices are used", arguments: [Fixtures.profile(sessions: 3, minutes: 40, effort: .moderate)])
    func allowedChoicesUsed(_ profile: AthleteProfile) {
        let frame = planner.frame(for: profile, startingOn: Fixtures.start)
        #expect(frame.level == .intermediate)
        let guidance = PlanGuidance(
            hardSlots: [
                SlotGuidance(base: .longIntervals, build: .longIntervals, peak: .shortIntervals),
                SlotGuidance(base: .norwegian4x4, build: .shortIntervals, peak: .shortIntervals),
            ],
            easyMinutes: [30, 32, 34, 34, 36, 38, 40, 40, 40, 40]
        )
        let result = plan(profile, guidance)
        #expect(result.adjustedChoices == 0)
        let archetypes = Set(result.block.sessions.map(\.archetype))
        #expect(archetypes.isSuperset(of: [.longIntervals, .norwegian4x4, .shortIntervals]))
        let easy = result.block.weeks[1].sessions.first { $0.archetype == .easyAerobic }
        #expect(easy?.structure.totalMinutes == 32)
    }

    @Test("Hostile guidance still gives a safe plan", arguments: cases)
    func hostileGuidanceIsSafe(_ profile: AthleteProfile, _ guidance: PlanGuidance) {
        let result = plan(profile, guidance)
        let block = result.block
        let maxMinutes = profile.availability.maxSessionMinutes
        #expect(!block.sessions.isEmpty)

        for session in block.sessions {
            #expect(profile.availability.weekdays.contains(Fixtures.calendar.component(.weekday, from: session.date)))
            #expect(session.structure.totalMinutes <= max(maxMinutes, TrainingRules.minimumEasyMinutes))
            #expect(session.archetype.minimumLevel <= block.level)
            #expect(![.sprintIntervals, .hills].contains(session.archetype))
            // Only the planner places fitness tests; a coach can't.
            #expect(session.archetype != .benchmark || session.benchmark != nil)
            if session.isHard {
                let steps = session.structure.steps
                #expect(steps.prefix { $0.role == .warmUp }.map(\.seconds).reduce(0, +) >= 8 * 60)
                #expect(steps.reversed().prefix { $0.role == .coolDown }.map(\.seconds).reduce(0, +) >= 5 * 60)
            }
        }

        let hardDays = block.sessions.filter(\.isHard).map(\.date).sorted()
        for (earlier, later) in zip(hardDays, hardDays.dropFirst()) {
            #expect((Fixtures.calendar.dateComponents([.day], from: earlier, to: later).day ?? 0) >= 2)
        }

        // Hard minutes: at most 15% a week, compounded since the last rise.
        // Weeks with a fitness test are measurement weeks; progression is between training weeks.
        // A week with a fitness test is a measurement week: its time counts, but it neither
        // sets nor is checked against the training load.
        let normalWeeks = block.weeks.filter { !$0.isLighter }
        // A test week's load includes the test itself, its hardest work that week.
        var reference = Double(normalWeeks.first?.hardSeconds ?? 0)
        var weeksSince = 0
        for week in normalWeeks.dropFirst() {
            weeksSince += 1
            if week.sessions.contains(where: { $0.benchmark != nil }) { continue }
            let hard = Double(week.trainingHardSeconds)
            if hard > reference {
                #expect(hard <= reference * pow(1.15, Double(weeksSince)) + 1)
                reference = hard
                weeksSince = 0
            }
        }

        // Easy minutes: in range, the first week no longer than the rules' start, at most 10% more
        // than the last normal week, and lighter weeks lighter.
        let frame = planner.frame(for: profile, startingOn: Fixtures.start)
        var lastNormal: Int?
        for week in block.weeks {
            guard let easy = week.sessions.first(where: { $0.archetype == .easyAerobic })?.structure.totalMinutes else { continue }
            #expect(frame.easyMinutesRange.contains(easy))
            if let lastNormal {
                if week.isLighter {
                    #expect(easy < lastNormal || easy == TrainingRules.minimumEasyMinutes)
                } else {
                    #expect(Double(easy) <= max(Double(lastNormal), Double(lastNormal) * 1.10))
                }
            } else if week.index == 0 {
                // Week 0's easy session may have become the fitness test.
                #expect(easy <= frame.firstWeekEasyMinutes)
            }
            if !week.isLighter { lastNormal = easy }
        }
    }

    @Test("Every phase offers the coach at least one option for every level", arguments: TrainingLevel.allCases)
    func optionsExist(_ level: TrainingLevel) {
        for phase in [Phase.base, .build, .peak] {
            #expect(!Ladder.options(for: phase, level: level).isEmpty)
        }
        for slot in Ladder.defaultSlots(for: level) {
            #expect(Ladder.allows(slot.base, in: .base, after: nil, level: level))
            #expect(Ladder.allows(slot.build, in: .build, after: slot.base, level: level))
            #expect(Ladder.allows(slot.peak, in: .peak, after: slot.build, level: level))
        }
    }
}

@Suite("Easy progression")
struct EasyProgressionTests {
    @Test("Each style stays inside the rules, and steady is the 10% limit")
    func styles() {
        let profile = PlannerSafetyTests.profile(sessions: 3, minutes: 40, effort: .moderate)
        let planner = RuleBasedPlanner(calendar: PlannerSafetyTests.calendar)
        let frame = planner.frame(for: profile, startingOn: PlannerSafetyTests.start)
        #expect(EasyProgression.hold.minutes(in: frame).allSatisfy { $0 == frame.firstWeekEasyMinutes })
        for style in EasyProgression.allCases {
            let guidance = PlanGuidance(hardSlots: frame.defaults.hardSlots, easyMinutes: style.minutes(in: frame))
            let result = planner.makeBlock(for: profile, fitness: .nonExercise(for: profile, on: PlannerSafetyTests.start), startingOn: PlannerSafetyTests.start, guidance: guidance)
            #expect(result.adjustedChoices == 0, "\(style) needed clamping")
        }
        let steady = EasyProgression.steady.minutes(in: frame)
        #expect(steady.last! > steady.first!)
    }
}

/// Machines, the long day and fitness tests.
@Suite("Machines, long day and fitness tests")
struct MachinesAndTestsTests {
    static func profile(modes: Set<CardioMode>, days: Set<Int> = [2, 3, 4, 5, 6, 7, 1], perWeek: Int? = 4, longDay: Int? = 7, health: HealthScreen = HealthScreen()) -> AthleteProfile {
        AthleteProfile(
            goal: .getFitter, modes: modes,
            current: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate),
            birthYear: 1990, sex: .female, weightKg: 62, heightCm: 168,
            availability: Availability(weekdays: days, maxSessionMinutes: 90, sessionsPerWeek: perWeek, longDay: longDay),
            health: health
        )
    }

    static func plan(_ profile: AthleteProfile) -> TrainingBlock {
        let planner = RuleBasedPlanner(calendar: PlannerSafetyTests.calendar)
        return planner.makeBlock(for: profile, fitness: .nonExercise(for: profile, on: PlannerSafetyTests.start), startingOn: PlannerSafetyTests.start).block
    }

    @Test("Every chosen machine is used, and hard sessions avoid walking and swimming")
    func everyMachine() {
        let modes: Set<CardioMode> = [.outdoorRun, .indoorBike, .rower, .swim]
        let block = Self.plan(Self.profile(modes: modes))
        #expect(Set(block.sessions.map(\.mode)) == modes)
        #expect(block.sessions.filter { $0.isHard && $0.benchmark == nil }.allSatisfy { $0.mode != .swim && $0.mode != .walkHike })
    }

    @Test("The athlete's day count, days and long day are respected")
    func days() {
        let block = Self.plan(Self.profile(modes: [.outdoorRun], days: [2, 4, 6, 7], perWeek: 3, longDay: 7))
        let calendar = PlannerSafetyTests.calendar
        for week in block.weeks {
            #expect(week.sessions.count <= 3)
            #expect(week.sessions.allSatisfy { [2, 4, 6, 7].contains(calendar.component(.weekday, from: $0.date)) })
            if let saturday = week.sessions.first(where: { calendar.component(.weekday, from: $0.date) == 7 }) {
                #expect(!saturday.isHard || saturday.benchmark != nil)
            }
        }
        #expect(block.sessions.contains { $0.archetype == .longAerobic })
    }

    @Test("The first and last sessions are fitness tests on a suitable machine")
    func tests() throws {
        let block = Self.plan(Self.profile(modes: [.indoorBike]))
        let tests = block.sessions.filter { $0.benchmark != nil }
        #expect(tests.count == 2)
        #expect(tests.first?.benchmark == .cyclingRamp)
        #expect(tests.first?.mode == .indoorBike)
        #expect(block.weeks.first?.sessions.contains { $0.benchmark != nil } == true)
        #expect(block.weeks.last?.sessions.contains { $0.benchmark != nil } == true)
    }

    @Test("With intensity capped for health, the only test is the walk")
    func cappedTest() {
        let block = Self.plan(Self.profile(modes: [.outdoorRun, .indoorBike], health: HealthScreen(injury: true)))
        #expect(block.sessions.compactMap(\.benchmark).allSatisfy { $0 == .rockportWalk })
        #expect(!block.sessions.contains { $0.isHard })
    }

    @Test("A typed result outside the formula's range never becomes fitness")
    func resultRanges() {
        let profile = Self.profile(modes: [.outdoorRun])
        #expect(BenchmarkResult.cooper(distanceMeters: 2400).vo2Max(for: profile, on: PlannerSafetyTests.start).map { Int($0) } == 42)
        #expect(BenchmarkResult.cooper(distanceMeters: 24000).vo2Max(for: profile, on: PlannerSafetyTests.start) == nil)
        #expect(BenchmarkResult.ramp(peakWatts: 5).vo2Max(for: profile, on: PlannerSafetyTests.start) == nil)
    }
}
