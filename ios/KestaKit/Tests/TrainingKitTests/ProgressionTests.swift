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

    @Test("Too hard at the fewest reps: more recovery instead")
    func tooHardAtFloor() {
        let block = Self.block(nextReps: 2, todayReps: 2)
        let (adjusted, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: .tooHard))
        #expect(adjustment?.kind == .moreRecovery(seconds: 30))
        #expect(adjusted.sessions[2].structure.mainSetReps == 2)
        #expect(adjusted.sessions[2].structure.totalSeconds == block.sessions[2].structure.totalSeconds + 30)
    }

    @Test("A mid-session adaptation steps back too")
    func adaptedSession() {
        let block = Self.block()
        let adaptation = AdaptationRecord(trigger: .heartRateHigh, change: .shortenReps(percent: 25), atSecond: 900, line: "")
        let (_, adjustment) = TrainingRules.adjust(block, after: Self.record(for: block, rating: .right, adaptations: [adaptation]))
        #expect(adjustment?.kind == .fewerReps(from: 4, to: 3))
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
