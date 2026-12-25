import Foundation
import Testing
@testable import TrainingKit

@Suite("Where the athlete is in the plan")
struct PlanProgressTests {
    static let calendar = PlannerSafetyTests.calendar
    static let start = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400

    static func block(_ profile: AthleteProfile = PlannerSafetyTests.profile()) -> TrainingBlock {
        RuleBasedPlanner(calendar: calendar).makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start).block
    }

    static func record(day offset: Double, hard: Int = 0, easy: Int = 1_800, planned: UUID? = nil) -> SessionRecord {
        let begin = start.addingTimeInterval(offset * day + 36_000)
        var steps = [StepResult(role: .warmUp, effort: .easy, plannedSeconds: easy, actualSeconds: easy, skipped: false)]
        if hard > 0 { steps.append(StepResult(role: .work, effort: .hard, plannedSeconds: hard, actualSeconds: hard, skipped: false)) }
        return SessionRecord(plannedSessionID: planned, archetype: .easyAerobic, mode: .treadmill, startedAt: begin, endedAt: begin.addingTimeInterval(Double(easy + hard)), planned: SessionBuilder.easyAerobic(minutes: 30), steps: steps)
    }

    // MARK: Session state

    @Test("A planned session is upcoming, today's, then missed")
    func states() {
        let date = Self.start.addingTimeInterval(3 * Self.day)
        var session = PlannedSession(date: date, archetype: .easyAerobic, mode: .treadmill, structure: SessionBuilder.easyAerobic(minutes: 30))
        func state(_ now: Date) -> PlannedSessionState { session.state(on: now, calendar: Self.calendar) }
        #expect(state(date.addingTimeInterval(-1)) == .upcoming)
        #expect(state(date) == .today)
        #expect(state(date.addingTimeInterval(Self.day - 1)) == .today)
        #expect(state(date.addingTimeInterval(Self.day)) == .missed)
        session.status = .skipped
        #expect(state(date.addingTimeInterval(9 * Self.day)) == .skipped)
        session.status = .completed
        #expect(state(date.addingTimeInterval(9 * Self.day)) == .done)
    }

    // MARK: Weeks

    @Test("Plan weeks count from the block's first day and hold at both ends")
    func weeks() {
        let block = Self.block()
        func index(_ days: Double) -> Int { block.weekIndex(containing: Self.start.addingTimeInterval(days * Self.day), calendar: Self.calendar) }
        #expect(index(-5) == 0)
        #expect(index(0) == 0)
        #expect(index(6.9) == 0)
        #expect(index(7) == 1)
        #expect(index(500) == block.weeks.count - 1)
    }

    @Test("A week's sessions always fall on that week's seven days")
    func days() {
        let block = Self.block()
        for week in block.weeks {
            let days = block.days(inWeek: week.index, calendar: Self.calendar)
            #expect(days.count == 7)
            #expect(week.sessions.allSatisfy { days.contains($0.date) })
        }
    }

    @Test("From a past day, the next session is ahead of today")
    func next() {
        let block = Self.block()
        let today = Self.start.addingTimeInterval(10 * Self.day)
        let next = block.nextSession(after: Self.start, today: today, calendar: Self.calendar)
        #expect((next?.date ?? .distantPast) >= today)
        #expect(next?.date == block.sessions.map(\.date).filter { $0 >= today }.min())
        let later = block.nextSession(after: today.addingTimeInterval(7 * Self.day), today: today, calendar: Self.calendar)
        #expect((later?.date ?? .distantPast) > today.addingTimeInterval(7 * Self.day))
        #expect(block.nextSession(after: .distantFuture, today: today, calendar: Self.calendar) == nil)
    }

    // MARK: Block summary

    @Test("The summary counts the block's sessions and time, and leaves out other blocks'")
    func summary() {
        var block = Self.block()
        let ids = block.sessions.prefix(3).map(\.id)
        for id in ids { block.mutateSession(id) { $0.status = .completed } }
        let records = [Self.record(day: 0, hard: 600, planned: ids[0]), Self.record(day: 2), Self.record(day: -20, hard: 900)]
        let summary = BlockSummary(of: block, records: records, fitness: [], calendar: Self.calendar)
        #expect(summary.completed == 3)
        #expect(summary.planned == block.sessions.count)
        #expect(summary.activeSeconds == 4_200)
        #expect(summary.hardSeconds == 600)
        #expect(summary.latest == nil)
        #expect(summary.change == nil)
        #expect(!summary.reachedTarget)
    }

    @Test("A change is claimed only between values measured the same way")
    func change() {
        var block = Self.block()
        let test = FitnessEstimate(vo2Max: 40, source: .benchmark(.cooper12Minute), measuredAt: Self.start.addingTimeInterval(Self.day))
        block.startingFitness = test
        block.targetVO2Max = 42
        func summary(_ latest: FitnessEstimate) -> BlockSummary {
            BlockSummary(of: block, records: [], fitness: [test, latest], calendar: Self.calendar)
        }
        let later = Self.start.addingTimeInterval(50 * Self.day)
        let same = summary(FitnessEstimate(vo2Max: 42.5, source: .benchmark(.cooper12Minute), measuredAt: later))
        #expect(same.change == 2.5)
        #expect(same.reachedTarget)
        #expect(summary(FitnessEstimate(vo2Max: 44, source: .appleHealth, measuredAt: later)).change == nil)
        #expect(summary(test).latest == nil)
    }

    // MARK: Headline

    @Test("The headline never compares an estimate with a measurement, or two kinds of measurement")
    func headline() {
        func point(_ value: Double, _ source: VO2Source, _ days: Double) -> FitnessEstimate {
            FitnessEstimate(vo2Max: value, source: source, measuredAt: Self.start.addingTimeInterval(days * Self.day))
        }
        let guess = point(35, .nonExercise, 0)
        let watch = point(38, .appleHealth, 7), watchLater = point(39.2, .appleHealth, 30)
        let test = point(41, .benchmark(.cooper12Minute), 40)
        #expect(FitnessHeadline(points: []) == .estimated)
        #expect(FitnessHeadline(points: [guess]) == .estimated)
        #expect(FitnessHeadline(points: [guess, watch]) == .measured(watch))
        #expect(FitnessHeadline(points: [watchLater, guess, watch]) == .changed(from: watch, to: watchLater))
        #expect(FitnessHeadline(points: [guess, watch, watchLater, test]) == .measured(test))
        #expect(FitnessHeadline(points: [watch, point(38.4, .appleHealth, 20)]) == .steady(from: watch, to: point(38.4, .appleHealth, 20)))
        #expect(FitnessHeadline(points: [watch, point(36, .appleHealth, 20)]) == .changed(from: watch, to: point(36, .appleHealth, 20)))
    }
}

@Suite("The next block")
struct NextBlockTests {
    static let calendar = PlannerSafetyTests.calendar
    static let start = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400
    static func today(_ days: Double) -> Date { start.addingTimeInterval(days * day + 40_000) }
    static func morning(_ days: Double) -> Date { start.addingTimeInterval(days * day) }

    @Test("It starts today, after today's training, or two days after a hard session")
    func startDate() {
        func date(_ records: [SessionRecord]) -> Date { NextBlock.startDate(after: records, on: Self.today(10), calendar: Self.calendar) }
        #expect(date([]) == Self.morning(10))
        #expect(date([PlanProgressTests.record(day: 8, hard: 600)]) == Self.morning(10))
        #expect(date([PlanProgressTests.record(day: 9, hard: 600)]) == Self.morning(11))
        #expect(date([PlanProgressTests.record(day: 10)]) == Self.morning(11))
        #expect(date([PlanProgressTests.record(day: 10, hard: 600)]) == Self.morning(12))
    }

    @Test("A past event becomes getting fitter; one still ahead stays")
    func event() {
        var profile = PlannerSafetyTests.profile()
        profile.goal = .trainForEvent
        profile.eventDate = Self.morning(60)
        profile.eventGoal = "10K under 50 minutes"
        let block = PlanProgressTests.block(profile)
        let before = NextBlock.profile(from: profile, after: block, fitness: block.startingFitness, startingOn: Self.morning(40), calendar: Self.calendar)
        #expect(before == profile)
        let after = NextBlock.profile(from: profile, after: block, fitness: block.startingFitness, startingOn: Self.morning(61), calendar: Self.calendar)
        #expect(after.goal == .getFitter)
        #expect(after.eventDate == nil)
        #expect(after.eventGoal == nil)
    }

    @Test("A measured VO2 max raises the level by one at most, and health answers stay")
    func level() {
        var profile = PlannerSafetyTests.profile(sessions: 2, minutes: 30)
        profile.health = HealthScreen(injury: true, clearedByDoctor: true)
        let block = PlanProgressTests.block(profile)
        #expect(block.level == .beginner)
        let fit = FitnessEstimate(vo2Max: 60, source: .benchmark(.cooper12Minute), measuredAt: Self.morning(50))
        let next = NextBlock.profile(from: profile, after: block, fitness: fit, startingOn: Self.morning(56), calendar: Self.calendar)
        #expect(next.current.suggestedLevel == .intermediate)
        #expect(next.health == profile.health)
        let guess = FitnessEstimate(vo2Max: 60, source: .nonExercise, measuredAt: Self.morning(50))
        #expect(NextBlock.profile(from: profile, after: block, fitness: guess, startingOn: Self.morning(56), calendar: Self.calendar) == profile)
    }

    @Test("Turning 18 this year depends on the birthday")
    func age() {
        func check(_ year: Int, _ birthday: Bool? = nil) -> AgeCheck {
            AgeCheck(birthYear: year, hadBirthdayThisYear: birthday, on: Self.start, calendar: Self.calendar)
        }
        #expect(check(2007) == .oldEnough)
        #expect(check(2008) == .needsBirthday)
        #expect(check(2008, true) == .oldEnough)
        #expect(check(2008, false) == .tooYoung)
        #expect(check(2009) == .tooYoung)
        #expect(check(2009, true) == .tooYoung)
        #expect(check(1980, false) == .oldEnough)
    }

    @Test("New health answers and withdrawn clearance count as tightening; clearance doesn't")
    func tightening() {
        let well = PlannerSafetyTests.profile()
        var hurt = well
        hurt.health.injury = true
        var cleared = hurt
        cleared.health.clearedByDoctor = true
        var alsoPregnant = cleared
        alsoPregnant.health.pregnancy = true
        func tightens(_ old: AthleteProfile, _ new: AthleteProfile) -> Bool { TrainingRules.tightensSafety(from: old, to: new, on: Self.start) }
        #expect(tightens(well, hurt))
        #expect(!tightens(hurt, cleared))
        #expect(!tightens(hurt, well))
        #expect(tightens(cleared, hurt))
        #expect(tightens(cleared, alsoPregnant))
        #expect(!tightens(well, well))
        var older = well
        older.birthYear = 1950
        #expect(tightens(well, older))
        var lighter = well
        lighter.weightKg = 60
        #expect(!tightens(well, lighter))
    }

    @Test("Only the safer part of new health answers is taken on at once")
    func tightened() {
        let cleared = HealthScreen(injury: true, clearedByDoctor: true)
        // A new answer applies, and the old clearance doesn't cover it.
        #expect(cleared.tightened(toward: HealthScreen(injury: true, pregnancy: true, clearedByDoctor: true)) == HealthScreen(injury: true, pregnancy: true))
        // A withdrawn clearance applies.
        #expect(cleared.tightened(toward: HealthScreen(injury: true)) == HealthScreen(injury: true))
        // Removing an answer or giving a clearance waits for a review.
        #expect(HealthScreen(injury: true).tightened(toward: HealthScreen()) == HealthScreen(injury: true))
        #expect(HealthScreen(injury: true).tightened(toward: HealthScreen(injury: true, clearedByDoctor: true)) == HealthScreen(injury: true))
        #expect(cleared.tightened(toward: HealthScreen()) == cleared)
        #expect(HealthScreen().tightened(toward: HealthScreen()) == HealthScreen())
    }

    @Test("A new health answer caps every session still ahead, the athlete's own workouts too")
    func capsWhatIsAhead() throws {
        var profile = PlannerSafetyTests.profile()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        var block = planner.makeBlock(for: profile, fitness: FitnessEstimate(vo2Max: 45, source: .lab, measuredAt: Self.start), startingOn: Self.start).block
        // The athlete's own hard workout on a day the rules use.
        let hard = try #require(block.sessions.first { $0.isHard && $0.date >= Self.morning(8) })
        block.mutateSession(hard.id) { $0.archetype = .custom }
        profile.health.heartCondition = true
        var revised = planner.replan(block, for: profile, from: Self.today(7)).block
        revised.capIntensity(for: profile, from: Self.morning(7))
        let ahead = revised.sessions.filter { $0.date >= Self.morning(7) }
        #expect(ahead.contains { $0.archetype == .custom })
        #expect(ahead.allSatisfy { $0.structure.peakEffort <= .steady })
        // What was planned before today is history, and stays as it was.
        #expect(revised.sessions.filter { $0.date < Self.morning(7) } == block.sessions.filter { $0.date < Self.morning(7) })
    }
}
