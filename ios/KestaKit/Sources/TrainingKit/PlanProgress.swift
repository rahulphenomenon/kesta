import Foundation

// Where the athlete is in a plan: what each session's day means today, the plan week, and what
// a finished block added up to. Everything here only reads the plan.

/// A planned session, seen from today.
public enum PlannedSessionState: Hashable, Sendable {
    case done
    /// The athlete was away or chose to leave it out.
    case skipped
    /// Its day passed without it. It's never made up later (docs/TRAINING.md §4).
    case missed
    /// Today's, still to do.
    case today
    case upcoming
}

extension PlannedSession {
    public func state(on now: Date, calendar: Calendar = .current) -> PlannedSessionState {
        switch status {
        case .completed: return .done
        case .skipped: return .skipped
        case .planned:
            let today = calendar.startOfDay(for: now)
            let day = calendar.startOfDay(for: date)
            if day < today { return .missed }
            return day == today ? .today : .upcoming
        }
    }
}

extension TrainingBlock {
    /// The plan week `date` falls in, held to the block's first and last week. Plan weeks run
    /// from the block's first day, which isn't always the calendar week's.
    public func weekIndex(containing date: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate), to: calendar.startOfDay(for: date)).day ?? 0
        return min(max(days / 7, 0), max(weeks.count - 1, 0))
    }

    /// The seven days of a plan week, from the block's first day.
    public func days(inWeek index: Int, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: startDate)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: index * 7 + $0, to: start) }
    }

    /// The first session still to do after `day`. Looking back at a past day finds today's or
    /// one still ahead, never a session whose day has gone.
    public func nextSession(after day: Date, today: Date, calendar: Calendar = .current) -> PlannedSession? {
        let day = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: today)
        return sessions
            .filter { session in
                let date = calendar.startOfDay(for: session.date)
                return session.status == .planned && date > day && date >= today
            }
            .min { $0.date < $1.date }
    }
}

/// What a block added up to: the receipt shown when it's over.
public struct BlockSummary: Hashable, Sendable {
    public var weeks: Int
    /// Sessions the plan asked for, and how many of them were done.
    public var planned: Int
    public var completed: Int
    /// Time in every session done during the block, planned or not.
    public var activeSeconds: Int
    public var hardSeconds: Int
    public var start: FitnessEstimate
    /// The latest value measured since the block started. `nil` when nothing was.
    public var latest: FitnessEstimate?
    public var target: Double

    public init(of block: TrainingBlock, records: [SessionRecord], fitness: [FitnessEstimate], calendar: Calendar = .current) {
        let first = calendar.startOfDay(for: block.startDate)
        let end = calendar.date(byAdding: .day, value: block.weeks.count * 7, to: first) ?? first
        let ids = Set(block.sessions.map(\.id))
        let mine = records.filter { record in
            if let id = record.plannedSessionID, ids.contains(id) { return true }
            return record.startedAt >= first && record.startedAt < end
        }
        weeks = block.weeks.count
        planned = block.sessions.count
        completed = block.sessions.filter { $0.status == .completed }.count
        activeSeconds = mine.map(\.activeSeconds).reduce(0, +)
        hardSeconds = mine.map { IntensitySplit.of($0).hardSeconds }.reduce(0, +)
        start = block.startingFitness
        target = block.targetVO2Max
        latest = fitness
            .filter { FitnessTrend.isMeasured($0) && $0.measuredAt >= first && $0 != block.startingFitness && $0.measuredAt > block.startingFitness.measuredAt }
            .max { $0.measuredAt < $1.measuredAt }
    }

    /// How much VO2 max changed. `nil` unless both values were measured the same way: a watch's
    /// estimate and a fitness test can differ without anything having changed.
    public var change: Double? {
        guard let latest, latest.source == start.source, FitnessTrend.isMeasured(start) else { return nil }
        return latest.vo2Max - start.vo2Max
    }

    /// Whether the latest measured value reached the block's target.
    public var reachedTarget: Bool { latest.map { $0.vo2Max >= target } ?? false }
}

/// What the measured values say about fitness, for the one sentence that opens Progress.
public enum FitnessHeadline: Hashable, Sendable {
    /// Nothing measured yet: the plan runs on an estimate.
    case estimated
    /// One value, or none that can be compared with it.
    case measured(FitnessEstimate)
    /// Two values measured the same way, the first in the block and the latest.
    case changed(from: FitnessEstimate, to: FitnessEstimate)
    /// The same, but closer than a measurement can tell apart.
    case steady(from: FitnessEstimate, to: FitnessEstimate)

    /// Kesta's choice: a difference under 0.5 ml/kg/min isn't worth calling a change.
    public static let smallestChange = 0.5

    public init(points: [FitnessEstimate]) {
        let measured = points.filter(FitnessTrend.isMeasured).sorted { $0.measuredAt < $1.measuredAt }
        guard let latest = measured.last else {
            self = .estimated
            return
        }
        guard let first = measured.first(where: { $0.source == latest.source }), first.measuredAt < latest.measuredAt else {
            self = .measured(latest)
            return
        }
        // Compared as shown, to one decimal, so the sentence and the figures always agree.
        let difference = abs((latest.vo2Max * 10).rounded() - (first.vo2Max * 10).rounded()) / 10
        self = difference >= Self.smallestChange ? .changed(from: first, to: latest) : .steady(from: first, to: latest)
    }
}
