import Foundation
import Testing
@testable import TrainingKit

/// What the athlete can tell the coach mid-session, and time away with free days
/// (docs/TRAINING.md §3 and §4). The rules decide; a model only chooses among what they allow.
@Suite("Coach rules")
struct CoachRulesTests {
    static let steps = SessionBuilder.norwegian4x4(reps: 4).steps
    /// The first work rep.
    static var firstRep: Int { steps.firstIndex { $0.role == .work }! }

    @Test("Pain and feeling unwell only ever end the hard work, even past the adaptation limit")
    func painEndsHardWork() {
        for trigger in [AdaptationTrigger.pain, .unwell] {
            let options = TrainingRules.reportOptions(for: trigger, steps: Self.steps, after: Self.firstRep, canAdapt: false)
            #expect(options == [.coolDownNow])
            let after = TrainingRules.apply(.coolDownNow, to: Self.steps, after: Self.firstRep)
            #expect(after[(Self.firstRep + 1)...].allSatisfy { $0.role == .coolDown })
            #expect(after.last?.role == .coolDown)
        }
    }

    @Test("Pain in the warm-up skips the rest of it too; on the last step it still counts")
    func painEarlyAndLate() {
        let easedFromStart = TrainingRules.apply(.coolDownNow, to: Self.steps, after: 0)
        #expect(easedFromStart.dropFirst().allSatisfy { $0.role == .coolDown })
        let last = Self.steps.count - 1
        #expect(TrainingRules.reportOptions(for: .pain, steps: Self.steps, after: last, canAdapt: true) == [.coolDownNow])
        #expect(TrainingRules.apply(.coolDownNow, to: Self.steps, after: last) == Self.steps)
        let easy = SessionBuilder.easyAerobic(minutes: 30).steps
        #expect(TrainingRules.reportOptions(for: .unwell, steps: easy, after: 0, canAdapt: true) == [.coolDownNow])
    }

    @Test("No report ever makes the session harder or longer")
    func neverHarder() {
        for trigger in [AdaptationTrigger.tooHard, .feelingOff, .pain, .unwell] {
            for change in TrainingRules.reportOptions(for: trigger, steps: Self.steps, after: Self.firstRep, canAdapt: true) {
                let after = TrainingRules.apply(change, to: Self.steps, after: Self.firstRep)
                let hardBefore = Self.steps.filter { $0.role == .work }.map(\.seconds).reduce(0, +)
                let hardAfter = after.filter { $0.role == .work }.map(\.seconds).reduce(0, +)
                #expect(hardAfter <= hardBefore)
                #expect(after.map(\.effort).max()! <= Self.steps.map(\.effort).max()!)
            }
        }
        #expect(TrainingRules.reportOptions(for: nil, steps: Self.steps, after: Self.firstRep, canAdapt: true).isEmpty)
    }

    @Test("An off day lowers the effort of the remaining reps by one level, keeping their length")
    func easeEffort() {
        let after = TrainingRules.apply(.easeEffort, to: Self.steps, after: Self.firstRep)
        for index in Self.steps.indices where index > Self.firstRep && Self.steps[index].role == .work {
            #expect(after[index].effort == EffortLevel(rawValue: Self.steps[index].effort.rawValue - 1))
            #expect(after[index].seconds == Self.steps[index].seconds)
        }
        #expect(after[Self.firstRep] == Self.steps[Self.firstRep])
    }

    @Test("Fewer reps drops the last reps with their recoveries and always keeps one")
    func dropReps() {
        let after = TrainingRules.apply(.dropReps(count: 2), to: Self.steps, after: Self.firstRep)
        #expect(after.filter { $0.role == .work }.count == 2)
        #expect(after.last?.role == .coolDown)
        let all = TrainingRules.apply(.dropReps(count: 10), to: Self.steps, after: Self.firstRep)
        #expect(TrainingRules.workRepsLeft(in: all, after: Self.firstRep) == 1)
    }

    @Test("Words that sound like danger are recognised")
    func dangerWords() {
        #expect(TrainingRules.soundsUnwell("I've got chest pain"))
        #expect(TrainingRules.soundsUnwell("feeling really dizzy"))
        #expect(!TrainingRules.soundsUnwell("I didn't sleep well"))
    }

    // MARK: - Away with free days

    static let calendar = PlannerSafetyTests.calendar
    static let start = PlannerSafetyTests.start
    static func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: start)! }

    static func plan() -> (TrainingBlock, AthleteProfile) {
        let profile = MachinesAndTestsTests.profile(modes: [.outdoorRun, .indoorBike])
        let block = RuleBasedPlanner(calendar: calendar).makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start).block
        return (block, profile)
    }

    @Test("Away a week but free on Wednesday: the week's best session moves there, the rest are skipped, and the first hard session back is lighter")
    func awayWithAFreeDay() throws {
        let (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        // Week 3 (Monday 7 to Sunday 13 December), free on Wednesday 9 December.
        let monday = Self.day(14), sunday = Self.day(20), wednesday = Self.day(16)
        let inWeek = block.sessions.filter { $0.date >= monday && $0.date <= sunday && $0.status == .planned }
        try #require(inWeek.count >= 2)
        let best = inWeek.max { ($0.isHard ? 1 : 0, $0.structure.hardSeconds) < ($1.isHard ? 1 : 0, $1.structure.hardSeconds) }!
        let result = try planner.apply(.away(from: monday, through: sunday, trainOn: [wednesday]), to: block, profile: profile, today: Self.start).get()
        let revised = result.revision.block
        let week = revised.sessions.filter { $0.date >= monday && $0.date <= sunday && $0.status == .planned }
        #expect(week.count == 1)
        #expect(week.first.map { Self.calendar.isDate($0.date, inSameDayAs: wednesday) } == true)
        #expect(week.first?.id == best.id || week.first?.archetype == best.archetype || !best.isHard)
        // Nothing is stacked later: the block has the same planned sessions outside the week.
        let outside = { (block: TrainingBlock) in block.sessions.filter { ($0.date < monday || $0.date > sunday) }.map(\.id) }
        #expect(Set(outside(block)) == Set(outside(revised)))
        // Easing back in: the first hard session after the week has one rep fewer, or more
        // rest when its reps are already at the minimum. Never more work.
        let firstBack = { (block: TrainingBlock) in block.sessions.filter { $0.date > sunday && $0.isHard && $0.benchmark == nil && $0.status == .planned }.min { $0.date < $1.date } }
        let before = try #require(firstBack(block)), after = try #require(firstBack(revised))
        #expect(after.structure != before.structure)
        #expect(after.structure.hardSeconds <= before.structure.hardSeconds)
        if let reps = before.structure.mainSetReps, reps > TrainingRules.minimumReps(for: before.archetype) {
            #expect(after.structure.mainSetReps == reps - 1)
        }
        #expect(result.revision.changes.allSatisfy { $0.date >= Self.start })
    }

    @Test("A hard session never lands next to another hard day when it moves to a free day")
    func awayKeepsHardDaysApart() throws {
        let (block, profile) = Self.plan()
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        for free in 14...20 {
            guard case .success(let result) = planner.apply(.away(from: Self.day(14), through: Self.day(20), trainOn: [Self.day(free)]), to: block, profile: profile, today: Self.start) else { continue }
            let hard = result.revision.block.sessions.filter { $0.status == .planned && ($0.isHard || $0.benchmark != nil) }.map { Self.calendar.startOfDay(for: $0.date) }.sorted()
            for (a, b) in zip(hard, hard.dropFirst()) {
                #expect((Self.calendar.dateComponents([.day], from: a, to: b).day ?? 0) >= 2)
            }
        }
    }

    // MARK: - The week after pain or feeling unwell

    static func record(on session: PlannedSession, _ trigger: AdaptationTrigger?, rating: EffortRating? = nil) -> SessionRecord {
        var record = SessionRecord(plannedSessionID: session.id, archetype: session.archetype, mode: session.mode, startedAt: session.date, endedAt: session.date.addingTimeInterval(1_200), planned: session.structure, steps: [], rating: rating)
        if let trigger { record.adaptations = [AdaptationRecord(trigger: trigger, change: .coolDownNow, atSecond: 300, line: "")] }
        return record
    }

    @Test("Pain or feeling unwell makes everything in the next seven days easy, and nothing after that harder", arguments: [AdaptationTrigger.pain, .unwell])
    func easyWeek(_ trigger: AdaptationTrigger) throws {
        let (block, _) = Self.plan()
        let session = try #require(block.sessions.first { $0.isHard && $0.date >= Self.day(14) })
        let until = session.date.addingTimeInterval(7 * 86_400)
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(on: session, trigger))
        let harder = block.sessions.filter { $0.id != session.id && $0.status == .planned && $0.date >= session.date && $0.date <= until && $0.structure.peakEffort > .easy }
        try #require(!harder.isEmpty)
        for after in adjusted.sessions where after.id != session.id && after.date >= session.date && after.date <= until {
            #expect(after.structure.peakEffort <= .easy)
            #expect(!after.isHard && after.benchmark == nil)
            let before = try #require(block.sessions.first { $0.id == after.id })
            #expect(after.structure.totalMinutes <= max(before.structure.totalMinutes, TrainingRules.minimumEasyMinutes))
        }
        guard case .easyWeek(let count, _)? = adjustment?.kind else { Issue.record("Expected an easy week"); return }
        #expect(count == harder.count)
        #expect(adjusted.revision == block.revision + 1)
        for (before, after) in zip(block.sessions, adjusted.sessions) where before.date > until || before.date < session.date {
            #expect(after.structure.hardSeconds <= before.structure.hardSeconds)
        }
    }

    @Test("Other reasons for easing leave the week alone")
    func noEasyWeek() throws {
        let (block, _) = Self.plan()
        let session = try #require(block.sessions.first { $0.isHard })
        for trigger in [AdaptationTrigger.tooHard, .feelingOff, nil] {
            #expect(TrainingRules.adjust(block, after: Self.record(on: session, trigger, rating: .right)).block.easyOnlyUntil == nil)
        }
    }

    @Test("A plan edit can't bring hard work back into the easy week")
    func editsKeepTheWeekEasy() throws {
        let (block, profile) = Self.plan()
        let session = try #require(block.sessions.first { $0.isHard && $0.date >= Self.day(14) })
        let eased = TrainingRules.adjust(block, after: Self.record(on: session, .pain)).block
        let until = try #require(eased.easyOnlyUntil)
        let today = Self.calendar.startOfDay(for: session.date)
        let planner = RuleBasedPlanner(calendar: Self.calendar)
        var checked = 0
        let hardLater = eased.sessions.filter { $0.isHard && $0.date > until }.prefix(2)
        let moves = hardLater.map { PlanEdit.move(session: $0.date, to: Self.calendar.date(byAdding: .day, value: 3, to: today)!) }
        for edit in moves + [.setMachines([.rower]), .setDays([1, 2, 4, 6]), .setDaysPerWeek(4)] {
            guard case .success(let result) = planner.apply(edit, to: eased, profile: profile, today: today) else { continue }
            checked += 1
            #expect(result.revision.block.sessions.filter { $0.status == .planned && $0.date > session.date && $0.date <= until }.allSatisfy { $0.structure.peakEffort <= .easy })
        }
        #expect(checked >= 2)
    }
}
