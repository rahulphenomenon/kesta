import Foundation
import Testing
@testable import TrainingKit

/// Editing the plan mid-block (docs/TRAINING.md §3, "Changing the plan").
@Suite("Replanning mid-block")
struct ReplanTests {
    typealias Fixtures = MachinesAndTestsTests
    static let calendar = PlannerSafetyTests.calendar
    static let start = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400

    static func block(_ profile: AthleteProfile) -> TrainingBlock {
        RuleBasedPlanner(calendar: calendar).makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start).block
    }

    /// Two weeks in, with the first three sessions done.
    static func midBlock(_ profile: AthleteProfile) -> (TrainingBlock, Date) {
        var block = block(profile)
        for session in block.sessions.prefix(3) { block.mutateSession(session.id) { $0.status = .completed } }
        return (block, start.addingTimeInterval(14 * day))
    }

    @Test("Past and finished sessions stay exactly as they were; the block keeps its start and target")
    func keepsThePast() {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike])
        let (block, today) = Self.midBlock(profile)
        var changed = profile
        changed.modes = [.rower]
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        let before = block.sessions.filter { $0.date < today || $0.status != .planned }
        let after = revision.block.sessions.filter { $0.date < today || $0.status != .planned }
        #expect(before == after)
        #expect(revision.block.startDate == block.startDate)
        #expect(revision.block.startingFitness == block.startingFitness)
        #expect(revision.block.targetVO2Max == block.targetVO2Max)
        #expect(revision.block.id == block.id)
        #expect(revision.block.revision == block.revision + 1)
    }

    @Test("A new health answer limits the athlete's own workouts too")
    func healthLimitsCustomWorkouts() throws {
        let profile = Fixtures.profile(modes: [.outdoorRun])
        var (block, today) = Self.midBlock(profile)
        let target = try #require(block.sessions.first { $0.date >= today && $0.isHard })
        block.mutateSession(target.id) { $0.archetype = .custom }
        var changed = profile
        changed.health.chestPain = true
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        let own = try #require(revision.block.sessions.first { $0.id == target.id })
        #expect(own.archetype == .custom)
        #expect(revision.block.sessions.filter { $0.date >= today }.allSatisfy { $0.structure.peakEffort <= .steady })
        #expect(revision.changes.contains { $0.after?.id == target.id })
    }

    @Test("An edit overtaken by another change keeps both, and never lifts a health limit")
    func mergesProfileChanges() {
        let old = Fixtures.profile(modes: [.outdoorRun])
        var edited = old
        edited.weightKg += 5
        edited.modes = [.rower]
        var current = old
        current.health.injury = true
        current.availability.maxSessionMinutes += 5
        let merged = current.applying(changesFrom: old, to: edited)
        #expect(merged.weightKg == edited.weightKg)
        #expect(merged.modes == [.rower])
        #expect(merged.health.injury)
        #expect(merged.availability == current.availability)

        var cleared = old
        cleared.health.clearedByDoctor = true
        #expect(!current.applying(changesFrom: old, to: cleared).health.clearedByDoctor)
    }

    @Test("New machines are used from today on, and only from today on")
    func newMachines() {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike])
        let (block, today) = Self.midBlock(profile)
        var changed = profile
        changed.modes = [.rower, .swim]
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        let future = revision.block.sessions.filter { $0.date >= today }
        #expect(!future.isEmpty)
        #expect(future.allSatisfy { [.rower, .swim].contains($0.mode) || $0.benchmark != nil })
        #expect(!revision.changes.isEmpty)
        #expect(revision.changes.allSatisfy { $0.date >= today })
    }

    @Test("Dropping a machine moves only its sessions")
    func onlyAffectedSessionsMove() {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike, .rower])
        let (block, today) = Self.midBlock(profile)
        var changed = profile
        changed.modes = [.outdoorRun, .indoorBike]
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        #expect(!revision.changes.isEmpty)
        #expect(revision.changes.allSatisfy { $0.before?.mode == .rower })
    }

    @Test("A new machine gets sessions; machines still allowed keep theirs")
    func addedMachineIsUsed() {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike])
        let (block, today) = Self.midBlock(profile)
        var changed = profile
        changed.modes = [.outdoorRun, .indoorBike, .swim]
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        #expect(revision.block.sessions.contains { $0.date >= today && $0.mode == .swim })
        #expect(revision.changes.allSatisfy { $0.after?.mode == .swim })
    }

    @Test("Days ruled out are respected from today on")
    func newDays() {
        let profile = Fixtures.profile(modes: [.outdoorRun], days: [2, 3, 4, 5, 6, 7, 1], perWeek: 4, longDay: 7)
        let (block, today) = Self.midBlock(profile)
        var changed = profile
        changed.availability = Availability(weekdays: [2, 4, 6], maxSessionMinutes: 60, sessionsPerWeek: 3, longDay: 6)
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        for session in revision.block.sessions where session.date >= today {
            #expect([2, 4, 6].contains(Self.calendar.component(.weekday, from: session.date)))
            #expect(session.structure.totalMinutes <= 60)
        }
    }

    @Test("No hard sessions on consecutive days, across the edit too")
    func noBackToBackAcrossTheCut() {
        for cut in 8...20 {
            let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike], days: [2, 3, 4, 5, 6, 7, 1], perWeek: 5)
            var block = Self.block(profile)
            let today = Self.start.addingTimeInterval(Double(cut) * Self.day)
            for session in block.sessions where session.date < today { block.mutateSession(session.id) { $0.status = .completed } }
            var changed = profile
            changed.availability = Availability(weekdays: [2, 3, 4, 5, 6, 7, 1], maxSessionMinutes: 90, sessionsPerWeek: 6, longDay: 1)
            let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
            let hardDays = revision.block.sessions.filter(\.isHard).map(\.date).sorted()
            for (earlier, later) in zip(hardDays, hardDays.dropFirst()) {
                #expect((Self.calendar.dateComponents([.day], from: earlier, to: later).day ?? 0) >= 2, "cut on day \(cut)")
            }
        }
    }

    @Test("A session stepped back after a rating keeps its step back when only the machines change")
    func keepsAdjustments() throws {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike])
        var (block, today) = Self.midBlock(profile)
        let next = try #require(block.sessions.first { $0.date >= today && $0.isHard && $0.benchmark == nil })
        let fewer = try #require(next.structure.withMainSetReps(delta: -1, minimum: 1))
        block.mutateSession(next.id) { $0.structure = fewer }
        var changed = profile
        changed.modes = [.rower, .indoorBike]
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: changed, from: today)
        let after = try #require(revision.block.sessions.first { $0.date == next.date })
        #expect(after.structure == fewer)
        #expect(after.id == next.id)
    }

    @Test("The same profile changes nothing")
    func sameProfileNoChange() {
        let profile = Fixtures.profile(modes: [.outdoorRun, .indoorBike])
        let (block, today) = Self.midBlock(profile)
        let revision = RuleBasedPlanner(calendar: Self.calendar).replan(block, for: profile, from: today)
        #expect(revision.changes.isEmpty)
    }
}

/// Single edits the athlete asks for in words: the rules allow or refuse each one.
@Suite("Plan edits")
struct PlanEditTests {
    static let calendar = PlannerSafetyTests.calendar
    static let day: TimeInterval = 86_400
    var planner: RuleBasedPlanner { RuleBasedPlanner(calendar: Self.calendar) }

    func setup() -> (TrainingBlock, AthleteProfile, Date) {
        let profile = MachinesAndTestsTests.profile(modes: [.outdoorRun, .indoorBike, .swim])
        let block = ReplanTests.block(profile)
        return (block, profile, PlannerSafetyTests.start.addingTimeInterval(7 * Self.day))
    }

    @Test("A hard session can't move next to another hard session, or onto a taken day")
    func moveRules() throws {
        let (block, profile, today) = setup()
        let hard = block.sessions.filter { $0.isHard && $0.benchmark == nil && $0.date >= today }
        let first = try #require(hard.first)
        let second = try #require(hard.dropFirst().first)
        let nextToSecond = second.date.addingTimeInterval(Self.day)
        if !block.sessions.contains(where: { Self.calendar.isDate($0.date, inSameDayAs: nextToSecond) }) {
            #expect(throws: PlanEditRefusal.hardDaysTooClose) { try planner.apply(.move(session: first.date, to: nextToSecond), to: block, profile: profile, today: today).get() }
        }
        #expect(throws: PlanEditRefusal.dayTaken) { try planner.apply(.move(session: first.date, to: second.date), to: block, profile: profile, today: today).get() }
        #expect(throws: PlanEditRefusal.inThePast) { try planner.apply(.move(session: first.date, to: today.addingTimeInterval(-2 * Self.day)), to: block, profile: profile, today: today).get() }
    }

    @Test("Intervals never move to swimming or walking; a test stays on a machine its protocol allows")
    func swapRules() throws {
        let (block, profile, today) = setup()
        let hard = try #require(block.sessions.first { $0.isHard && $0.benchmark == nil && $0.date >= today })
        #expect(throws: PlanEditRefusal.machineNotForIntervals) { try planner.apply(.swapMachine(session: hard.date, to: .swim), to: block, profile: profile, today: today).get() }
        let other: CardioMode = hard.mode == .rower ? .indoorBike : .rower
        let result = try planner.apply(.swapMachine(session: hard.date, to: other), to: block, profile: profile, today: today).get()
        #expect(result.revision.block.sessions.first { $0.id == hard.id }?.mode == other)
        #expect(result.revision.changes.count == 1)
        if let test = block.sessions.last(where: { $0.benchmark != nil }) {
            #expect(throws: PlanEditRefusal.machineNotForTest) { try planner.apply(.swapMachine(session: test.date, to: .swim), to: block, profile: profile, today: today).get() }
        }
    }

    @Test("Being away skips those sessions and never stacks them later")
    func skip() throws {
        let (block, profile, today) = setup()
        let result = try planner.apply(.skip(from: today, through: today.addingTimeInterval(6 * Self.day)), to: block, profile: profile, today: today).get()
        let skipped = result.revision.block.sessions.filter { $0.status == .skipped }
        #expect(!skipped.isEmpty)
        #expect(skipped.allSatisfy { $0.date >= today && $0.date < today.addingTimeInterval(7 * Self.day) })
        #expect(result.revision.block.sessions.count == block.sessions.count)
        let later = block.sessions.filter { $0.date >= today.addingTimeInterval(7 * Self.day) }
        #expect(later == result.revision.block.sessions.filter { $0.date >= today.addingTimeInterval(7 * Self.day) })
    }
}
