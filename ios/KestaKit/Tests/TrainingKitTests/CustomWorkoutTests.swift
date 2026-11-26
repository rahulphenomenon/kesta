import Foundation
import Testing
@testable import TrainingKit

/// Workouts the athlete builds: the rules still decide (docs/TRAINING.md §2, §3, §6).
@Suite("Workouts the athlete builds")
struct CustomWorkoutTests {
    static let calendar = PlannerSafetyTests.calendar
    static let start = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400

    static func intervals(_ effort: EffortLevel = .hard, reps: Int = 5, work: Int = 180, warmUp: Int = 10, coolDown: Int = 10) -> CustomWorkout {
        CustomWorkout(
            name: "5 × 3 min", mode: .rower, warmUpMinutes: warmUp,
            main: .intervals(.init(reps: reps, workSeconds: work, workEffort: effort, recoverySeconds: 120)),
            coolDownMinutes: coolDown
        )
    }

    @Test("A well-built workout runs as built: warm-up with pickups, every rep, cool-down")
    func asBuilt() {
        let profile = PlannerSafetyTests.profile(sessions: 4, minutes: 50, effort: .moderate)
        let checked = TrainingRules.check(Self.intervals(), for: profile, on: Self.start)
        #expect(checked.adjustments.isEmpty)
        let steps = checked.structure.steps
        #expect(steps.filter { $0.role == .work }.count == 5)
        #expect(steps.filter { $0.role == .work }.allSatisfy { $0.seconds == 180 && $0.effort == .hard })
        #expect(steps.filter { $0.role == .recovery }.count == 4)
        #expect(steps.filter { $0.role == .warmUp }.map(\.seconds).reduce(0, +) == 10 * 60)
        #expect(steps.filter { $0.role == .coolDown }.map(\.seconds).reduce(0, +) == 10 * 60)
        #expect(steps.first?.role == .warmUp && steps.last?.role == .coolDown)
    }

    @Test("Hard work gets at least an 8-minute warm-up and a 5-minute cool-down")
    func warmUpAndCoolDownMinimums() {
        let profile = PlannerSafetyTests.profile(sessions: 4, minutes: 50, effort: .moderate)
        let checked = TrainingRules.check(Self.intervals(warmUp: 2, coolDown: 0), for: profile, on: Self.start)
        #expect(checked.adjustments.contains(.warmUpLengthened(toMinutes: 8)))
        #expect(checked.adjustments.contains(.coolDownLengthened(toMinutes: 5)))
        #expect(checked.structure.steps.filter { $0.role == .warmUp }.map(\.seconds).reduce(0, +) >= 8 * 60)
        #expect(checked.structure.steps.filter { $0.role == .coolDown }.map(\.seconds).reduce(0, +) >= 5 * 60)
    }

    @Test("An easy zone 2 session needs no warm-up and keeps exactly what was built")
    func easyContinuous() {
        let profile = PlannerSafetyTests.profile()
        let workout = CustomWorkout(name: "", mode: .indoorBike, warmUpMinutes: 0, main: .continuous(minutes: 45, effort: .easy), coolDownMinutes: 0)
        let checked = TrainingRules.check(workout, for: profile, on: Self.start)
        #expect(checked.adjustments.isEmpty)
        #expect(checked.structure.steps == [.minutes(.work, 45, .easy)])
    }

    @Test("A health-screen answer caps every step at Steady until clearance")
    func healthCap() {
        let profile = PlannerSafetyTests.profile(health: HealthScreen(chestPain: true))
        let checked = TrainingRules.check(Self.intervals(.veryHard), for: profile, on: Self.start)
        #expect(checked.adjustments.contains(.effortCapped(at: .steady)))
        #expect(checked.structure.peakEffort <= .steady)
    }

    @Test("Beginners' Very hard reps become Hard")
    func beginnerGate() {
        let beginner = PlannerSafetyTests.profile(sessions: 0, minutes: 0, effort: .easy)
        let checked = TrainingRules.check(Self.intervals(.veryHard, work: 30), for: beginner, on: Self.start)
        #expect(checked.adjustments.contains(.veryHardEased))
        #expect(checked.structure.peakEffort == .hard)
    }

    @Test("Values outside the builder's ranges come back inside them")
    func limits() {
        let wild = CustomWorkout(
            name: String(repeating: "x", count: 90), mode: .rower, warmUpMinutes: 400,
            main: .intervals(.init(reps: 99, workSeconds: 1, workEffort: .hard, recoverySeconds: 9_999, recoveryEffort: .veryHard, sets: 40, setRestSeconds: 1)),
            coolDownMinutes: -3
        ).limited
        #expect(wild.name.count == CustomWorkout.Limits.nameLength)
        #expect(wild.warmUpMinutes == 30 && wild.coolDownMinutes == 0)
        guard case .intervals(let set) = wild.main else { Issue.record("Expected intervals"); return }
        #expect(set.reps == 30 && set.workSeconds == 10 && set.recoverySeconds == 600 && set.sets == 5 && set.setRestSeconds == 60)
        #expect(set.recoveryEffort == .steady)
    }

    @Test("Sets repeat the reps with the longer rest between them, not after the last")
    func sets() {
        let profile = PlannerSafetyTests.profile(sessions: 4, minutes: 50, effort: .moderate)
        let workout = CustomWorkout(name: "", mode: .indoorBike, warmUpMinutes: 10, main: .intervals(.init(reps: 4, workSeconds: 60, workEffort: .hard, recoverySeconds: 60, sets: 3, setRestSeconds: 240)), coolDownMinutes: 5)
        let steps = TrainingRules.check(workout, for: profile, on: Self.start).structure.steps
        #expect(steps.filter { $0.role == .work }.count == 12)
        #expect(steps.filter { $0.role == .recovery && $0.seconds == 240 }.count == 2)
    }

    // MARK: Putting it in the plan

    static func plan() -> (TrainingBlock, AthleteProfile) {
        let profile = MachinesAndTestsTests.profile(modes: [.outdoorRun, .indoorBike, .rower])
        return (MachinesAndTestsTests.plan(profile), profile)
    }

    static func session(_ effort: EffortLevel, profile: AthleteProfile) -> PlannedSession {
        let workout: CustomWorkout = effort.isHard
            ? intervals(effort)
            : CustomWorkout(name: "Zone 2", mode: .rower, warmUpMinutes: 0, main: .continuous(minutes: 40, effort: effort), coolDownMinutes: 0)
        return TrainingRules.session(for: TrainingRules.check(workout, for: profile, on: start), on: start, calendar: calendar)
    }

    @Test("An easy workout replaces that day's planned session, with its id, and nothing else moves")
    func replacesTheDay() throws {
        let (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        let target = try #require(block.sessions.first { $0.benchmark == nil && $0.date > Self.start.addingTimeInterval(7 * Self.day) })
        let result = try planner.apply(.place(Self.session(.easy, profile: profile), on: target.date), to: block, profile: profile, today: Self.start).get()
        #expect(result.revision.changes.count == 1)
        let placed = try #require(result.revision.block.sessions.first { $0.id == target.id })
        #expect(placed.archetype == .custom && placed.customName == "Zone 2")
        #expect(result.revision.block.sessions.count == block.sessions.count)
    }

    @Test("A hard workout is refused next to another hard day or a fitness test")
    func hardSpacing() throws {
        let (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        let hard = try #require(block.sessions.first { $0.isHard && $0.benchmark == nil && $0.date > Self.start.addingTimeInterval(7 * Self.day) })
        let nextDay = hard.date.addingTimeInterval(Self.day)
        let result = planner.apply(.place(Self.session(.hard, profile: profile), on: nextDay), to: block, profile: profile, today: Self.start)
        #expect(throws: PlanEditRefusal.hardDaysTooClose) { try result.get() }

        let test = try #require(block.sessions.first { $0.benchmark != nil })
        let afterTest = planner.apply(.place(Self.session(.hard, profile: profile), on: test.date.addingTimeInterval(Self.day)), to: block, profile: profile, today: Self.start)
        #expect(throws: PlanEditRefusal.tooCloseToTest) { try afterTest.get() }
    }

    @Test("A fitness test is never replaced, and the past and finished days are off limits")
    func protectedDays() throws {
        var (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        let test = try #require(block.sessions.first { $0.benchmark != nil })
        #expect(throws: PlanEditRefusal.wouldReplaceTest) {
            try planner.apply(.place(Self.session(.easy, profile: profile), on: test.date), to: block, profile: profile, today: Self.start).get()
        }
        let done = try #require(block.sessions.first { $0.benchmark == nil && $0.date > Self.start.addingTimeInterval(7 * Self.day) })
        block.mutateSession(done.id) { $0.status = .completed }
        #expect(throws: PlanEditRefusal.dayTaken) {
            try planner.apply(.place(Self.session(.easy, profile: profile), on: done.date), to: block, profile: profile, today: Self.start).get()
        }
        #expect(throws: PlanEditRefusal.inThePast) {
            try planner.apply(.place(Self.session(.easy, profile: profile), on: Self.start.addingTimeInterval(-Self.day)), to: block, profile: profile, today: Self.start).get()
        }
    }

    @Test("A placed workout survives a change of machines, and never changes the plan's progression")
    func survivesReplanAndProgression() throws {
        let (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        let target = try #require(block.sessions.first { !$0.isHard && $0.benchmark == nil && $0.date > Self.start.addingTimeInterval(14 * Self.day) })
        let placed = try planner.apply(.place(Self.session(.easy, profile: profile), on: target.date), to: block, profile: profile, today: Self.start).get().revision.block
        var changed = profile
        changed.modes = [.outdoorRun]
        let replanned = planner.replan(placed, for: changed, from: Self.start.addingTimeInterval(7 * Self.day))
        #expect(replanned.block.sessions.contains { $0.id == target.id && $0.archetype == .custom })

        let record = SessionRecord(plannedSessionID: target.id, archetype: .custom, mode: .rower, startedAt: target.date, endedAt: target.date, planned: target.structure, steps: [], rating: .tooHard)
        let (after, adjustment) = TrainingRules.adjust(placed, after: record)
        #expect(adjustment == nil)
        #expect(after.sessions.first { $0.id == target.id }?.status == .completed)
        #expect(after.sessions.filter { $0.id != target.id }.map(\.structure) == placed.sessions.filter { $0.id != target.id }.map(\.structure))
    }
}
