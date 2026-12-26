import Foundation
import TrainingKit

/// Everything Progress shows, worked out in one go away from the main thread, so a long history
/// never holds up scrolling. Plain values: the views only draw it.
nonisolated struct ProgressSummary: Sendable {
    let points: [FitnessEstimate]
    let headline: FitnessHeadline
    let projection: FitnessTrend.Projection?
    let nextTest: PlannedSession?
    let records: [MachineRecords]
    let efforts: [ProgressModel.EffortGroup]
    let predictions: [RacePrediction.Prediction]
    let split: IntensitySplit
    let consistency: ProgressModel.Consistency
    let sessions: SessionLookup
    /// Which plan week it is, from 0.
    let week: Int

    /// What the summary is worked out from. Values only, so it can leave the main actor.
    struct Input: Sendable {
        var snapshot: TrainingStore.Snapshot
        /// Workouts from the glasses, already measured (`ProgressModel.activities(from:)`).
        var glasses: [Activity]
        var healthVO2Max: [FitnessEstimate]
        var healthWorkouts: [Activity]
        var efforts: [UUID: [BestEffortDistance: BestEfforts.Effort]]
        var raceMeters: [Double]
        var now: Date
        var calendar: Calendar
    }

    init(_ input: Input) {
        let snapshot = input.snapshot
        let points = ProgressModel.fitnessPoints(for: snapshot, health: input.healthVO2Max, calendar: input.calendar)
        self.points = points
        headline = FitnessHeadline(points: points)
        projection = ProgressModel.projection(for: snapshot, points: points, now: input.now)
        nextTest = ProgressModel.nextTest(in: snapshot.block, now: input.now, calendar: input.calendar)
        records = PersonalRecords.records(for: ProgressModel.activities(for: snapshot) + input.glasses + input.healthWorkouts)
        efforts = ProgressModel.effortGroups(for: snapshot, efforts: input.efforts)
        let bases = ProgressModel.raceBases(for: snapshot, efforts: input.efforts, health: input.healthWorkouts)
        predictions = input.raceMeters.compactMap { RacePrediction.predict($0, from: bases, now: input.now) }
        split = ProgressModel.weekSplit(for: snapshot, now: input.now, calendar: input.calendar)
        consistency = ProgressModel.consistency(for: snapshot, now: input.now, calendar: input.calendar)
        sessions = SessionLookup(snapshot.block)
        week = snapshot.block.weekIndex(containing: input.now, calendar: input.calendar)
    }

    /// The same work off the caller's actor.
    @concurrent static func make(_ input: Input) async -> ProgressSummary {
        ProgressSummary(input)
    }
}

/// The plan's sessions by id, so a list of finished ones finds each name at once instead of
/// searching the block for every row.
nonisolated struct SessionLookup: Sendable {
    private let byID: [UUID: PlannedSession]

    init(_ block: TrainingBlock) {
        byID = Dictionary(block.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A finished session as it sits in the plan, for its name.
    func planned(for session: CompletedSession) -> PlannedSession {
        session.record.plannedSessionID.flatMap { byID[$0] } ?? ProgressModel.unplanned(session)
    }
}
