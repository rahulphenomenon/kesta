import Foundation
import Testing
@testable import TrainingKit

/// Post-session progression (docs/TRAINING.md §4, "After a session").
@Suite("Post-session progression")
struct ProgressionTests {
    static let day: TimeInterval = 86_400
    static let start = PlannerSafetyTests.start

    static func block(nextReps: Int = 4, todayReps: Int = 3) -> TrainingBlock {
        let today = PlannedSession(date: start, archetype: .norwegian4x4, mode: .indoorBike, structure: SessionBuilder.norwegian4x4(reps: todayReps))
        let easy = PlannedSession(date: start.addingTimeInterval(day), archetype: .easyAerobic, mode: .indoorBike, structure: SessionBuilder.easyAerobic(minutes: 30))
        let next = PlannedSession(date: start.addingTimeInterval(3 * day), archetype: .norwegian4x4, mode: .indoorBike, structure: SessionBuilder.norwegian4x4(reps: nextReps))
        return TrainingBlock(
            goal: .getFitter,
            startDate: start,
            level: .intermediate,
            startingFitness: FitnessEstimate(vo2Max: 40, source: .nonExercise, measuredAt: start),
            targetVO2Max: 43,
            weeks: [PlanWeek(index: 0, phase: .base, isLighter: false, sessions: [today, easy, next])]
        )
    }

    static func record(for block: TrainingBlock, rating: EffortRating, adaptations: [AdaptationRecord] = []) -> SessionRecord {
        let today = block.sessions[0]
        return SessionRecord(
            plannedSessionID: today.id,
            archetype: today.archetype,
            mode: today.mode,
            startedAt: start.addingTimeInterval(3600),
            endedAt: start.addingTimeInterval(5400),
            planned: today.structure,
            steps: [],
            adaptations: adaptations,
            rating: rating
        )
    }

    @Test("Too hard: one rep fewer next time, and today is marked done")
    func tooHard() {
        let block = Self.block()
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: .tooHard))
        #expect(adjustment?.kind == .fewerReps(from: 4, to: 3))
        #expect(adjusted.sessions[2].structure.mainSetReps == 3)
        #expect(adjusted.sessions[0].status == .completed)
        #expect(adjusted.revision == block.revision + 1)
    }

    @Test("A fitness test is marked done but never changes the next test")
    func benchmarkNeverProgresses() {
        let first = PlannedSession(date: Self.start, archetype: .benchmark, mode: .outdoorRun, structure: BenchmarkTest.oneAndHalfMile.structure, benchmark: .oneAndHalfMile)
        let last = PlannedSession(date: Self.start.addingTimeInterval(40 * Self.day), archetype: .benchmark, mode: .outdoorRun, structure: BenchmarkTest.cooper12Minute.structure, benchmark: .cooper12Minute)
        var block = Self.block()
        block.weeks[0].sessions = [first, last]
        for rating in [EffortRating.hard, .tooHard] {
            let record = SessionRecord(plannedSessionID: first.id, archetype: .benchmark, mode: .outdoorRun, startedAt: Self.start, endedAt: Self.start.addingTimeInterval(1800), planned: first.structure, steps: [], rating: rating)
            let (adjusted, adjustment) = TrainingRules.adjust(block, after: record)
            #expect(adjustment == nil)
            #expect(adjusted.sessions[0].status == .completed)
            #expect(adjusted.sessions[1].structure == last.structure)
            #expect(adjusted.revision == block.revision)
        }
    }

    @Test("Too hard at the fewest reps: more recovery instead")
    func tooHardAtFloor() {
        let block = Self.block(nextReps: 2, todayReps: 2)
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: .tooHard))
        #expect(adjustment?.kind == .moreRecovery(seconds: 30))
        #expect(adjusted.sessions[2].structure.mainSetReps == 2)
        #expect(adjusted.sessions[2].structure.totalSeconds == block.sessions[2].structure.totalSeconds + 30)
    }

    @Test("A change for measured high heart rate steps back; one for demo heart rate doesn't")
    func adaptedSession() {
        let block = Self.block()
        let adaptation = AdaptationRecord(trigger: .heartRateHigh, change: .shortenReps(percent: 25), atSecond: 900, line: "")
        var measured = Self.record(for: block, rating: .right, adaptations: [adaptation])
        measured.heartRateProvenance = .measured(source: "Apple Watch")
        #expect(TrainingRules.adjust(block, after: measured).adjustment?.kind == .fewerReps(from: 4, to: 3))
        var demo = measured
        demo.heartRateProvenance = .demo
        #expect(TrainingRules.adjust(block, after: demo).adjustment?.kind == .asPlanned)
    }

    @Test("A cut session steps back even without a rating; an uncut unrated one changes nothing")
    func unrated() {
        let block = Self.block()
        var cut = Self.record(for: block, rating: .right)
        cut.rating = nil
        cut.endedEarly = true
        #expect(TrainingRules.adjust(block, after: cut).adjustment?.kind == .fewerReps(from: 4, to: 3))
        var whole = cut
        whole.endedEarly = false
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: whole)
        #expect(adjustment == nil)
        #expect(adjusted.sessions[0].status == .completed)
    }

    @Test("Sets of reps at the floor get more rest between reps inside each set")
    func setsAtFloor() throws {
        let start = Self.start
        let short = SessionBuilder.shortIntervals(reps: 8, sets: 1)
        let today = PlannedSession(date: start, archetype: .shortIntervals, mode: .rower, structure: short)
        let next = PlannedSession(date: start.addingTimeInterval(3 * Self.day), archetype: .shortIntervals, mode: .rower, structure: short)
        let block = TrainingBlock(goal: .getFitter, startDate: start, level: .intermediate, startingFitness: FitnessEstimate(vo2Max: 40, source: .nonExercise, measuredAt: start), targetVO2Max: 43, weeks: [PlanWeek(index: 0, phase: .base, isLighter: false, sessions: [today, next])])
        let record = SessionRecord(plannedSessionID: today.id, archetype: .shortIntervals, mode: .rower, startedAt: start, endedAt: start, planned: short, steps: [], rating: .tooHard)
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: record)
        #expect(adjustment?.kind == .moreRecovery(seconds: 30))
        let recoveries = adjusted.sessions[1].structure.steps.filter { $0.role == .recovery }
        #expect(recoveries.allSatisfy { $0.seconds == 60 })
        #expect(recoveries.count == 7)
    }

    @Test("Hard: the next session repeats today's instead of progressing")
    func hard() {
        let block = Self.block()
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: .hard))
        #expect(adjustment?.kind == .repeatSession)
        #expect(adjusted.sessions[2].structure == block.sessions[0].structure)
    }

    @Test("Right or easy: as planned")
    func asPlanned() {
        let block = Self.block()
        for rating in [EffortRating.right, .easy] {
            let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: rating))
            #expect(adjustment?.kind == .asPlanned)
            #expect(adjusted.sessions[2] == block.sessions[2])
        }
    }
}
