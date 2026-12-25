import CoreLocation
import Foundation
import Observation
import TrainingKit

/// Everything the Progress tab shows, worked out from the athlete's saved plan and sessions
/// (`ProgressSummary`). It only reads: nothing here changes the plan.
@MainActor
@Observable
final class ProgressModel {
    /// Each outdoor session's best efforts, by session. A session whose route has no times
    /// (saved before times were kept) has none.
    private(set) var effortsBySession: [UUID: [BestEffortDistance: BestEfforts.Effort]] = [:]
    private var measured: Set<UUID> = []
    /// What Apple Health adds: VO2 max history, heart trends and other apps' workouts.
    private(set) var health = HealthService.Progress()

    /// What the tab draws. `nil` until it has been worked out the first time.
    private(set) var summary: ProgressSummary?
    /// Reading Apple Health's history, which can take a few seconds.
    private(set) var isReadingHealth = false
    private var healthReads = 0

    /// What the summary depends on. A change here means working it out again.
    nonisolated struct Inputs: Equatable {
        var block: UUID
        var revision: Int
        var modes: Set<CardioMode>
        var sessions: [UUID]
        var fitness: [FitnessEstimate]
        var glasses: [String]
        var today: Date
        /// Counts the reads of Apple Health, rather than comparing a year of samples.
        var healthReads: Int
        var efforts: Set<UUID>
    }

    func inputs(for snapshot: TrainingStore.Snapshot?, glasses: [GlassesSession], today: Date) -> Inputs? {
        guard let snapshot else { return nil }
        return Inputs(
            block: snapshot.block.id, revision: snapshot.block.revision, modes: snapshot.profile.modes,
            sessions: snapshot.sessions.map(\.id), fitness: [snapshot.block.startingFitness] + (snapshot.fitnessHistory ?? []),
            glasses: glasses.map(\.id), today: today, healthReads: healthReads, efforts: Set(effortsBySession.keys)
        )
    }

    /// Works out the summary away from the main thread. A newer request replaces an older one.
    func summarize(_ snapshot: TrainingStore.Snapshot?, glasses: [GlassesSession]) async {
        guard let snapshot else {
            summary = nil
            return
        }
        let input = ProgressSummary.Input(
            snapshot: snapshot, glasses: Self.activities(from: glasses), healthVO2Max: health.vo2Max, healthWorkouts: health.workouts,
            efforts: effortsBySession, raceMeters: RaceDistance.predicted, now: .now, calendar: .current
        )
        let result = await ProgressSummary.make(input)
        guard !Task.isCancelled else { return }
        summary = result
    }

    /// Reads the last year from Apple Health. Nothing changes without access.
    func loadHealth(from service: HealthService) async {
        guard service.access == .asked else { return }
        isReadingHealth = true
        defer { isReadingHealth = false }
        let start = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
        let progress = await service.progress(since: start)
        guard !Task.isCancelled else { return }
        health = progress
        healthReads += 1
    }

    /// Times the best efforts of sessions not measured yet, one route at a time and off the main
    /// thread. Routes never change once saved, so each is read once while the app runs.
    func measure(_ sessions: [CompletedSession]) async {
        var found: [UUID: [BestEffortDistance: BestEfforts.Effort]] = [:]
        for session in sessions where session.record.mode.usesGPS && !measured.contains(session.id) {
            let distances = BestEffortDistance.distances(for: session.record.mode)
            if !distances.isEmpty {
                let efforts = await Self.efforts(over: distances, in: session.id)
                guard !Task.isCancelled else { break }
                if !efforts.isEmpty { found[session.id] = efforts }
            }
            measured.insert(session.id)
        }
        // Together, so the figures settle once.
        if !found.isEmpty { effortsBySession.merge(found) { _, new in new } }
    }

    /// Empty when the session has no route with times.
    @concurrent private static func efforts(over distances: [BestEffortDistance], in session: UUID) async -> [BestEffortDistance: BestEfforts.Effort] {
        guard let route = RouteStore.loadTimed(for: session) else { return [:] }
        let samples = samples(along: route)
        var efforts: [BestEffortDistance: BestEfforts.Effort] = [:]
        for distance in distances {
            efforts[distance] = BestEfforts.fastest(covering: distance.meters, in: samples)
        }
        return efforts
    }

    /// Metres covered at each point of a route. A gap left by a pause counts as the straight
    /// line between where the athlete stopped and started again, and its time counts too.
    nonisolated static func samples(along route: [CLLocation]) -> [BestEfforts.Sample] {
        var covered = 0.0
        var previous: CLLocation?
        return route.map { location in
            if let previous { covered += location.distance(from: previous) }
            previous = location
            return BestEfforts.Sample(distance: covered, time: location.timestamp.timeIntervalSince1970)
        }
    }

    // MARK: - Best efforts

    /// The best efforts for one kind of outdoor training.
    nonisolated struct EffortGroup: Identifiable, Sendable {
        nonisolated enum Kind: Sendable { case onFoot, onBike }
        var kind: Kind
        var entries: [EffortEntry]
        var id: Kind { kind }
    }

    nonisolated struct EffortEntry: Identifiable, Sendable {
        var distance: BestEffortDistance
        /// The fastest so far, and the session it was in. `nil` until a session covers it.
        var best: (effort: BestEfforts.Effort, session: CompletedSession)?
        var id: BestEffortDistance { distance }
    }

    /// One group for each kind of outdoor training the athlete does or has done.
    nonisolated static func effortGroups(for snapshot: TrainingStore.Snapshot, efforts: [UUID: [BestEffortDistance: BestEfforts.Effort]]) -> [EffortGroup] {
        let modes = snapshot.profile.modes.union(snapshot.sessions.map(\.record.mode))
        var groups: [EffortGroup] = []
        if modes.contains(.outdoorRun) || modes.contains(.walkHike) {
            groups.append(group(.onFoot, modes: [.outdoorRun, .walkHike], in: snapshot.sessions, efforts: efforts))
        }
        if modes.contains(.outdoorRide) {
            groups.append(group(.onBike, modes: [.outdoorRide], in: snapshot.sessions, efforts: efforts))
        }
        return groups
    }

    nonisolated private static func group(_ kind: EffortGroup.Kind, modes: Set<CardioMode>, in sessions: [CompletedSession], efforts: [UUID: [BestEffortDistance: BestEfforts.Effort]]) -> EffortGroup {
        let mode = kind == .onFoot ? CardioMode.outdoorRun : .outdoorRide
        let candidates = sessions.filter { modes.contains($0.record.mode) }
        let entries = BestEffortDistance.distances(for: mode).map { distance in
            let best = candidates
                .compactMap { session in efforts[session.id]?[distance].map { (effort: $0, session: session) } }
                .min { $0.effort.seconds < $1.effort.seconds }
            return EffortEntry(distance: distance, best: best)
        }
        return EffortGroup(kind: kind, entries: entries)
    }

    // MARK: - Fitness

    /// Every VO2 max the plan has recorded, oldest first: where the block started, then each
    /// test since. A test that reset the start appears once. Apple Health's estimates from the
    /// block's start on join them, the latest of each week, so a watch's daily values don't
    /// crowd the chart.
    nonisolated static func fitnessPoints(for snapshot: TrainingStore.Snapshot, health: [FitnessEstimate] = [], calendar: Calendar = .current) -> [FitnessEstimate] {
        var points = [snapshot.block.startingFitness]
        for estimate in snapshot.fitnessHistory ?? [] where !points.contains(estimate) {
            points.append(estimate)
        }
        let since = calendar.date(byAdding: .day, value: -14, to: snapshot.block.startDate) ?? snapshot.block.startDate
        var weekly: [Date: FitnessEstimate] = [:]
        for estimate in health where estimate.measuredAt >= since {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: estimate.measuredAt)?.start else { continue }
            if weekly[week].map({ $0.measuredAt < estimate.measuredAt }) ?? true { weekly[week] = estimate }
        }
        for estimate in weekly.values where !points.contains(estimate) {
            points.append(estimate)
        }
        return points.sorted { $0.measuredAt < $1.measuredAt }
    }

    /// Where VO2 max is heading by the block's last day, from the measured values: tests and
    /// Apple Health (`FitnessTrend`). `nil` until there are enough.
    nonisolated static func projection(for snapshot: TrainingStore.Snapshot, points: [FitnessEstimate], now: Date = .now) -> FitnessTrend.Projection? {
        guard let end = snapshot.block.endDate, end > now else { return nil }
        return FitnessTrend.projection(of: points, to: end, now: now)
    }

    // MARK: - Records

    /// Every workout finished in Kesta on this iPhone.
    nonisolated static func activities(for snapshot: TrainingStore.Snapshot) -> [Activity] {
        snapshot.sessions.map { session in
            Activity(id: session.id.uuidString, mode: session.record.mode, start: session.record.startedAt, seconds: Double(session.record.activeSeconds), meters: session.record.distanceMeters, origin: .kesta)
        }
    }

    /// Workouts finished on the glasses. Demo readings never count: such a workout keeps its
    /// time, never a simulated distance.
    static func activities(from glasses: [GlassesSession]) -> [Activity] {
        glasses.map { session in
            let mode: CardioMode = switch session.machine {
            case .bike: .indoorBike
            case .crossTrainer: .elliptical
            case .treadmill: .treadmill
            }
            let meters = session.treadmill.flatMap { $0.source == .demo || $0.distanceM <= 0 ? nil : Double($0.distanceM) }
            return Activity(id: session.id, mode: mode, start: session.finishedAt.addingTimeInterval(-Double(session.activeSeconds)), seconds: Double(session.activeSeconds), meters: meters, origin: .kesta)
        }
    }

    /// Recent runs and best efforts on foot, to predict race times from (`RacePrediction`).
    nonisolated static func raceBases(for snapshot: TrainingStore.Snapshot, efforts: [UUID: [BestEffortDistance: BestEfforts.Effort]], health: [Activity]) -> [RacePrediction.Basis] {
        var bases: [RacePrediction.Basis] = []
        for session in snapshot.sessions where session.record.mode == .outdoorRun {
            for (distance, effort) in efforts[session.id] ?? [:] {
                bases.append(RacePrediction.Basis(meters: distance.meters, seconds: effort.seconds, date: session.record.startedAt))
            }
        }
        for activity in health where activity.mode == .outdoorRun || activity.mode == .treadmill {
            guard let meters = activity.meters, meters >= 1_500, PersonalRecords.isPlausible(activity) else { continue }
            bases.append(RacePrediction.Basis(meters: meters, seconds: activity.seconds, date: activity.start))
        }
        return bases
    }

    /// Easy and hard time this plan week, from Kesta's sessions. The plan's own week, like every
    /// other "this week" in the app, so the figures always cover the same seven days.
    nonisolated static func weekSplit(for snapshot: TrainingStore.Snapshot, now: Date = .now, calendar: Calendar = .current) -> IntensitySplit {
        let days = snapshot.block.days(inWeek: snapshot.block.weekIndex(containing: now, calendar: calendar), calendar: calendar)
        guard let first = days.first, let end = days.last.flatMap({ calendar.date(byAdding: .day, value: 1, to: $0) }) else { return IntensitySplit() }
        return snapshot.sessions
            .filter { $0.record.startedAt >= first && $0.record.startedAt < end }
            .map { IntensitySplit.of($0.record) }
            .reduce(IntensitySplit(), +)
    }

    /// The next fitness test still to do.
    nonisolated static func nextTest(in block: TrainingBlock, now: Date = .now, calendar: Calendar = .current) -> PlannedSession? {
        let today = calendar.startOfDay(for: now)
        return block.sessions.first { $0.benchmark != nil && $0.status == .planned && $0.date >= today }
    }

    // MARK: - Consistency

    nonisolated struct WeekLoad: Identifiable, Sendable {
        var index: Int
        var plannedHardMinutes: Int
        var doneHardMinutes: Int
        var isCurrent: Bool
        var isFuture: Bool
        var id: Int { index }
    }

    nonisolated struct Consistency: Sendable {
        /// Sessions done, and those that were due by today.
        var done: Int
        var due: Int
        var doneThisWeek: Int
        var plannedThisWeek: Int
        var totalSeconds: Int
        var hardSeconds: Int
        var weeks: [WeekLoad]
        var longest: CompletedSession?
        /// The most hard minutes. `nil` when no session had any.
        var hardest: CompletedSession?
        var machines: [MachineTotal]
    }

    nonisolated struct MachineTotal: Identifiable, Sendable {
        var mode: CardioMode
        var sessions: Int
        var seconds: Int
        /// Metres measured by GPS. `nil` when none was.
        var meters: Double?
        var id: CardioMode { mode }
    }

    nonisolated static func consistency(for snapshot: TrainingStore.Snapshot, now: Date = .now, calendar: Calendar = .current) -> Consistency {
        let block = snapshot.block
        let sessions = snapshot.sessions
        let today = calendar.startOfDay(for: now)
        let currentWeek = block.weekIndex(containing: now, calendar: calendar)
        let all = block.sessions
        let done = all.filter { $0.status == .completed }.count
        let due = all.filter { $0.status == .completed || $0.date < today }.count
        let thisWeek = block.weeks.first { $0.index == currentWeek }?.sessions ?? []

        let weeks = block.weeks.map { week in
            let start = calendar.date(byAdding: .day, value: week.index * 7, to: block.startDate) ?? block.startDate
            let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
            let doneSeconds = sessions
                .filter { $0.record.startedAt >= start && $0.record.startedAt < end }
                .map { hardSeconds(of: $0.record) }
                .reduce(0, +)
            return WeekLoad(
                index: week.index,
                plannedHardMinutes: Int((Double(week.hardSeconds) / 60).rounded()),
                doneHardMinutes: Int((Double(doneSeconds) / 60).rounded()),
                isCurrent: week.index == currentWeek,
                isFuture: week.index > currentWeek
            )
        }

        let byMode = Dictionary(grouping: sessions) { $0.record.mode }
        var machines: [MachineTotal] = []
        for (mode, group) in byMode {
            let meters: [Double] = group.compactMap { $0.record.distanceMeters }
            let seconds: Int = group.map { $0.record.activeSeconds }.reduce(0, +)
            machines.append(MachineTotal(mode: mode, sessions: group.count, seconds: seconds, meters: meters.isEmpty ? nil : meters.reduce(0, +)))
        }
        machines.sort { $0.seconds == $1.seconds ? $0.sessions > $1.sessions : $0.seconds > $1.seconds }

        let hardest = sessions.max { hardSeconds(of: $0.record) < hardSeconds(of: $1.record) }
        return Consistency(
            done: done,
            due: due,
            doneThisWeek: thisWeek.filter { $0.status == .completed }.count,
            plannedThisWeek: thisWeek.count,
            totalSeconds: sessions.map(\.record.activeSeconds).reduce(0, +),
            hardSeconds: sessions.map { hardSeconds(of: $0.record) }.reduce(0, +),
            weeks: weeks,
            longest: sessions.max { $0.record.activeSeconds < $1.record.activeSeconds },
            hardest: hardest.flatMap { hardSeconds(of: $0.record) > 0 ? $0 : nil },
            machines: machines
        )
    }

    /// Seconds actually spent at Hard or Very hard.
    nonisolated static func hardSeconds(of record: SessionRecord) -> Int {
        record.steps.filter { $0.effort.isHard && !$0.skipped }.map(\.actualSeconds).reduce(0, +)
    }

    /// A finished session as it sits in the plan, for its name. For a list, use `SessionLookup`.
    nonisolated static func planned(for session: CompletedSession, in block: TrainingBlock) -> PlannedSession {
        if let id = session.record.plannedSessionID, let planned = block.sessions.first(where: { $0.id == id }) {
            return planned
        }
        return unplanned(session)
    }

    /// A session that isn't in this block (an extra one, or from an earlier block), from its record.
    nonisolated static func unplanned(_ session: CompletedSession) -> PlannedSession {
        let record = session.record
        return PlannedSession(id: record.id, date: record.startedAt, archetype: record.archetype, mode: record.mode, structure: record.planned, status: .completed)
    }
}
