import Foundation

// Mid-session adaptation and post-session progression (docs/TRAINING.md §4). The rules decide
// whether and how a session changes; a coach only phrases it.

/// Why the remaining intervals changed.
public enum AdaptationTrigger: String, Codable, Sendable {
    /// Heart rate stayed above the target ceiling during a work rep.
    case heartRateHigh
    /// Heart rate didn't come down enough by the end of a recovery.
    case slowRecovery
    /// The athlete said the session is too hard.
    case tooHard
    /// The athlete told the coach they're off today: poor sleep, stress, tired or heavy legs.
    case feelingOff
    /// The athlete told the coach something hurts, such as an old injury flaring up.
    case pain
    /// The athlete told the coach they feel unwell: dizzy, faint, sick or short of breath.
    case unwell

    /// Whether the athlete raised it, rather than a heart-rate reading.
    public var isAthleteReport: Bool {
        switch self {
        case .heartRateHigh, .slowRecovery: false
        case .tooHard, .feelingOff, .pain, .unwell: true
        }
    }
}

/// A change to the remaining intervals of a live session.
public enum AdaptationChange: Hashable, Codable, Sendable {
    /// Every remaining work rep gets shorter by this percentage.
    case shortenReps(percent: Int)
    /// Every remaining recovery between reps gets longer by this many seconds.
    case extendRecovery(seconds: Int)
    /// Every remaining work rep drops one effort level, never below steady. Lengths stay.
    case easeEffort
    /// The last `count` remaining work reps go, with the recoveries before them.
    case dropReps(count: Int)
    /// No more work: only the cool-down is left, whatever step the athlete is on.
    case coolDownNow
}

/// An adaptation as it happened, for the debrief.
public struct AdaptationRecord: Hashable, Codable, Sendable {
    public var trigger: AdaptationTrigger
    public var change: AdaptationChange
    /// Seconds into the session.
    public var atSecond: Int
    /// What the coach said.
    public var line: String

    public init(trigger: AdaptationTrigger, change: AdaptationChange, atSecond: Int, line: String) {
        self.trigger = trigger
        self.change = change
        self.atSecond = atSecond
        self.line = line
    }
}

/// How the session felt, rated by the athlete afterwards (docs/TRAINING.md §4).
public enum EffortRating: String, CaseIterable, Codable, Sendable {
    case easy
    case right
    case hard
    case tooHard
}

/// One step as it was done.
public struct StepResult: Hashable, Codable, Sendable {
    public var role: StepRole
    public var effort: EffortLevel
    public var plannedSeconds: Int
    public var actualSeconds: Int
    public var skipped: Bool
    public var averageHeartRate: Int?
    public var peakHeartRate: Int?
    /// Metres covered, measured by GPS on an outdoor session.
    public var distanceMeters: Double?

    public init(role: StepRole, effort: EffortLevel, plannedSeconds: Int, actualSeconds: Int, skipped: Bool, averageHeartRate: Int? = nil, peakHeartRate: Int? = nil, distanceMeters: Double? = nil) {
        self.distanceMeters = distanceMeters
        self.role = role
        self.effort = effort
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.skipped = skipped
        self.averageHeartRate = averageHeartRate
        self.peakHeartRate = peakHeartRate
    }
}

/// A finished session.
public struct SessionRecord: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var plannedSessionID: UUID?
    public var archetype: Archetype
    public var mode: CardioMode
    public var startedAt: Date
    public var endedAt: Date
    /// The session as planned, before any adaptation.
    public var planned: SessionStructure
    public var steps: [StepResult]
    /// Heart rate every five seconds of active time, when there was a heart-rate source.
    public var heartRate: [Int]
    /// Where the heart rate came from. `nil` when there was none.
    public var heartRateProvenance: Provenance?
    public var adaptations: [AdaptationRecord]
    /// Whether the athlete ended before the cool-down.
    public var endedEarly: Bool
    public var rating: EffortRating?
    /// Metres covered, measured by GPS on an outdoor session. `nil` without a GPS measurement.
    public var distanceMeters: Double?

    public init(
        id: UUID = UUID(),
        plannedSessionID: UUID?,
        archetype: Archetype,
        mode: CardioMode,
        startedAt: Date,
        endedAt: Date,
        planned: SessionStructure,
        steps: [StepResult],
        heartRate: [Int] = [],
        heartRateProvenance: Provenance? = nil,
        adaptations: [AdaptationRecord] = [],
        endedEarly: Bool = false,
        rating: EffortRating? = nil,
        distanceMeters: Double? = nil
    ) {
        self.distanceMeters = distanceMeters
        self.id = id
        self.plannedSessionID = plannedSessionID
        self.archetype = archetype
        self.mode = mode
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.planned = planned
        self.steps = steps
        self.heartRate = heartRate
        self.heartRateProvenance = heartRateProvenance
        self.adaptations = adaptations
        self.endedEarly = endedEarly
        self.rating = rating
    }

    public var activeSeconds: Int { steps.map(\.actualSeconds).reduce(0, +) }
    public var plannedWorkReps: Int { planned.steps.filter { $0.role == .work }.count }
    /// Whether the athlete said something hurt, or that they felt unwell, during the session.
    public var reportedPainOrUnwell: Bool { adaptations.contains { $0.trigger == .pain || $0.trigger == .unwell } }
    /// Work reps done in full or in part.
    public var completedWorkReps: Int { steps.filter { $0.role == .work && !$0.skipped && $0.actualSeconds > 0 }.count }
    public var workSteps: [StepResult] { steps.filter { $0.role == .work } }
    /// Whether any rep was cut: skipped, ended early, or shortened by an adaptation. A change
    /// made because of a simulated heart rate doesn't count, so demo data never changes the plan.
    public var cutShort: Bool {
        let measuredHeartRate = heartRateProvenance.map { $0 != .demo } ?? false
        return endedEarly
            || steps.contains { $0.role == .work && $0.skipped }
            || adaptations.contains { $0.trigger.isAthleteReport || ($0.trigger == .heartRateHigh && measuredHeartRate) }
    }
}

/// What the rules changed in the plan after a session.
public struct PlanAdjustment: Hashable, Codable, Sendable {
    public enum Kind: Hashable, Codable, Sendable {
        /// Progress as planned.
        case asPlanned
        /// The next similar session repeats this one instead of progressing.
        case repeatSession
        /// One rep fewer.
        case fewerReps(from: Int, to: Int)
        /// More recovery between reps.
        case moreRecovery(seconds: Int)
        /// The next week's harder sessions became easy ones, after pain or feeling unwell.
        /// `lighterAfter` when the next similar session past that week steps back too.
        case easyWeek(sessions: Int, lighterAfter: Bool)
    }

    public var kind: Kind
    /// The session that changed, or would have.
    public var sessionID: UUID
    public var sessionDate: Date
    /// How the session felt. `nil` when it was saved without a rating.
    public var rating: EffortRating?

    public init(kind: Kind, sessionID: UUID, sessionDate: Date, rating: EffortRating?) {
        self.kind = kind
        self.sessionID = sessionID
        self.sessionDate = sessionDate
        self.rating = rating
    }
}

extension TrainingRules {
    // MARK: Mid-session triggers (§4)

    /// Heart rate this far above the work zone's ceiling counts as too high.
    public static let heartRateCeilingMargin = 5
    /// How long heart rate must stay too high in a work rep before reps get shorter.
    public static let heartRateHighSeconds = 60
    /// By the end of a recovery, heart rate should be below this share of HRmax.
    public static let recoveryCeilingFraction = 0.75
    /// How much shorter the remaining reps get.
    public static let shortenRepsPercent = 25
    /// How much longer each remaining recovery gets after a slow recovery.
    public static let slowRecoveryExtraSeconds = 30
    /// How much longer each remaining recovery gets when the athlete asks for more rest.
    public static let tooHardExtraSeconds = 60
    /// No adapted work rep goes below this.
    public static let minimumWorkSeconds = 20
    /// At most this many adaptations per session; after that the athlete can still skip or end.
    public static let maxAdaptationsPerSession = 2

    /// The steps after applying `change` to everything after `current`.
    public static func apply(_ change: AdaptationChange, to steps: [SessionStep], after current: Int) -> [SessionStep] {
        var steps = steps
        guard current + 1 < steps.count else { return steps }
        switch change {
        case .dropReps(let count):
            return dropping(count, from: steps, after: current)
        case .coolDownNow:
            let tail = steps[(current + 1)...].filter { $0.role == .coolDown }
            return Array(steps[...current]) + tail
        case .easeEffort:
            for index in (current + 1)..<steps.count where steps[index].role == .work && steps[index].effort > .steady {
                steps[index].effort = EffortLevel(rawValue: steps[index].effort.rawValue - 1) ?? .steady
            }
            return steps
        case .shortenReps, .extendRecovery:
            break
        }
        let lastWork = steps.lastIndex { $0.role == .work } ?? -1
        for index in (current + 1)..<steps.count {
            guard case .time(let seconds) = steps[index].measure else { continue }
            switch change {
            case .shortenReps(let percent) where steps[index].role == .work:
                let shorter = Int((Double(seconds) * Double(100 - percent) / 100).rounded())
                steps[index].measure = .time(seconds: max(min(seconds, minimumWorkSeconds), shorter))
            case .extendRecovery(let extra) where steps[index].role == .recovery && index < lastWork:
                steps[index].measure = .time(seconds: seconds + extra)
            default:
                continue
            }
        }
        return steps
    }

    /// Removes the last `count` work reps after `current`, each with the recovery before it.
    /// At least one remaining rep stays; `coolDownNow` is the way to stop all work.
    private static func dropping(_ count: Int, from steps: [SessionStep], after current: Int) -> [SessionStep] {
        let remaining = steps.indices.filter { $0 > current && steps[$0].role == .work }
        let drop = min(count, remaining.count - 1)
        guard drop > 0 else { return steps }
        var removed = Set<Int>()
        for index in remaining.suffix(drop) {
            removed.insert(index)
            if index - 1 > current, steps[index - 1].role == .recovery { removed.insert(index - 1) }
        }
        return steps.indices.filter { !removed.contains($0) }.map { steps[$0] }
    }

    /// Work reps after `current`.
    public static func workRepsLeft(in steps: [SessionStep], after current: Int) -> Int {
        steps.indices.filter { $0 > current && steps[$0].role == .work }.count
    }

    /// What the athlete may be offered when they tell the coach how they feel mid-session, in
    /// order of preference. Only changes that alter the rest of the session are offered.
    ///
    /// The rules decide what each report allows (docs/TRAINING.md §4):
    /// - too hard: shorter reps, longer rests or one effort level down;
    /// - off today (sleep, stress, tired): one effort level down, shorter reps, or fewer reps;
    /// - pain: no more work, straight to the cool-down;
    /// - unwell: the same, with the session paused, and the coach says to stop and get help;
    /// - anything else (feeling good, a question): no change. Kesta never makes a session harder
    ///   mid-workout.
    ///
    /// Pain and feeling unwell always end the work, past the adaptation limit and on the last
    /// step too: leaving the current step is a change even when nothing follows it.
    public static func reportOptions(for trigger: AdaptationTrigger?, steps: [SessionStep], after current: Int, canAdapt: Bool) -> [AdaptationChange] {
        let candidates: [AdaptationChange]
        switch trigger {
        case .tooHard?:
            guard canAdapt else { return [] }
            candidates = [.easeEffort, .extendRecovery(seconds: tooHardExtraSeconds), .shortenReps(percent: shortenRepsPercent)]
        case .feelingOff?:
            guard canAdapt else { return [] }
            let left = workRepsLeft(in: steps, after: current)
            candidates = [.easeEffort, .shortenReps(percent: shortenRepsPercent), .dropReps(count: max(1, left / 3))]
        case .pain?, .unwell?:
            return [.coolDownNow]
        case .heartRateHigh?, .slowRecovery?, nil:
            return []
        }
        return candidates.filter { changes($0, steps: steps, after: current) }
    }

    /// Words that mean the athlete may be in danger. Whatever a model says, these end the hard
    /// work, pause the session, and the coach tells them to stop and get help.
    public static func soundsUnwell(_ text: String) -> Bool { SafetyTriage.soundsUnwell(text) }

    /// Words that say something hurts. Whatever a model says, these end the hard work.
    public static func soundsPainful(_ text: String) -> Bool { SafetyTriage.soundsPainful(text) }

    /// Whether `change` would alter anything after `current`.
    public static func changes(_ change: AdaptationChange, steps: [SessionStep], after current: Int) -> Bool {
        apply(change, to: steps, after: current) != steps
    }

    // MARK: Post-session progression (§4)

    /// The fewest reps each archetype's main set may have (docs/TRAINING.md §2).
    static func minimumReps(for archetype: Archetype) -> Int {
        switch archetype {
        case .tempo, .norwegian4x4: 2
        case .longIntervals: 3
        case .hills: 6
        case .shortIntervals: 8
        case .ronnestad30_15: 10
        case .easyAerobic, .longAerobic, .sprintIntervals, .benchmark, .custom: 1
        }
    }

    /// How long the plan stays easy after pain or feeling unwell (§6).
    public static let easyOnlyDays = 7

    /// What `record` changes in `block`. After pain or feeling unwell, everything in the next
    /// week becomes easy (§6). The next similar session steps back, repeats or goes ahead (§4).
    /// Returns `nil` for the adjustment when there is no rating or nothing ahead to change.
    public static func adjust(_ block: TrainingBlock, after record: SessionRecord) -> (block: TrainingBlock, adjustment: PlanAdjustment?) {
        var block = block
        if let plannedID = record.plannedSessionID {
            block.mutateSession(plannedID) { $0.status = .completed }
        }
        let eased = easeAfterPain(&block, after: record)
        var adjustment = progress(&block, after: record)
        if let first = eased.first {
            let steppedBack = switch adjustment?.kind {
            case .fewerReps?, .moreRecovery?: true
            default: false
            }
            adjustment = PlanAdjustment(kind: .easyWeek(sessions: eased.count, lighterAfter: steppedBack), sessionID: first.id, sessionDate: first.date, rating: record.rating)
        }
        if let adjustment, adjustment.kind != .asPlanned { block.revision += 1 }
        return (block, adjustment)
    }

    /// Keeps the week after `record` easy when the athlete reported pain or feeling unwell in it,
    /// whatever kind of session it was. Returns the sessions that changed, as they were.
    @discardableResult
    public static func easeAfterPain(_ block: inout TrainingBlock, after record: SessionRecord) -> [PlannedSession] {
        guard record.reportedPainOrUnwell else { return [] }
        let until = record.startedAt.addingTimeInterval(TimeInterval(easyOnlyDays) * 86_400)
        block.easyOnlyUntil = max(block.easyOnlyUntil ?? until, until)
        return block.keepEasy(from: record.startedAt)
    }

    /// The change to the next similar session (§4).
    private static func progress(_ block: inout TrainingBlock, after record: SessionRecord) -> PlanAdjustment? {
        let rating = record.rating
        // A cut session steps back whether or not it was rated (§4); otherwise a rating decides.
        // A fitness test measures; it never moves the training load. A workout the athlete
        // built isn't part of the plan's progression, so it changes nothing ahead either.
        guard record.archetype != .benchmark, record.archetype != .custom,
              rating != nil || record.cutShort,
              let next = block.sessions.first(where: { $0.status == .planned && $0.archetype == record.archetype && $0.date > record.startedAt && $0.id != record.plannedSessionID })
        else { return nil }

        let kind: PlanAdjustment.Kind
        if rating == .tooHard || record.cutShort {
            if let fewer = next.structure.withMainSetReps(delta: -1, minimum: minimumReps(for: next.archetype)) {
                kind = .fewerReps(from: next.structure.mainSetReps ?? 0, to: fewer.mainSetReps ?? 0)
                block.mutateSession(next.id) { $0.structure = fewer }
            } else if let rested = next.structure.withMainSetRecovery(extraSeconds: slowRecoveryExtraSeconds) {
                kind = .moreRecovery(seconds: slowRecoveryExtraSeconds)
                block.mutateSession(next.id) { $0.structure = rested }
            } else {
                kind = .asPlanned
            }
        } else if rating == .hard, next.structure.totalSeconds > record.planned.totalSeconds || next.structure.hardSeconds > record.planned.hardSeconds {
            kind = .repeatSession
            block.mutateSession(next.id) { $0.structure = record.planned }
        } else {
            kind = .asPlanned
        }
        return PlanAdjustment(kind: kind, sessionID: next.id, sessionDate: next.date, rating: rating)
    }
}

extension TrainingBlock {
    /// Makes every planned session from `date` until `easyOnlyUntil` easy, and returns the ones
    /// that changed, as they were. A built workout keeps its shape at an easy effort; anything
    /// else, fitness tests included, becomes an easy session no longer than it was.
    @discardableResult
    public mutating func keepEasy(from date: Date) -> [PlannedSession] {
        guard let until = easyOnlyUntil else { return [] }
        var changed: [PlannedSession] = []
        for week in weeks.indices {
            let easy = weeks[week].sessions.first { $0.archetype == .easyAerobic }?.structure.totalMinutes ?? TrainingRules.minimumEasyMinutes
            for index in weeks[week].sessions.indices {
                let session = weeks[week].sessions[index]
                guard session.status == .planned, session.date >= date, session.date <= until, session.structure.peakEffort > .easy else { continue }
                changed.append(session)
                if session.archetype == .custom {
                    weeks[week].sessions[index].structure = TrainingRules.clamp(session.structure, to: .easy)
                } else {
                    weeks[week].sessions[index] = PlannedSession(
                        id: session.id, date: session.date, archetype: .easyAerobic, mode: session.mode,
                        structure: SessionBuilder.easyAerobic(minutes: min(easy, session.displayMinutes))
                    )
                }
            }
        }
        return changed.sorted { $0.date < $1.date }
    }
}

extension TrainingBlock {
    public mutating func mutateSession(_ id: UUID, _ change: (inout PlannedSession) -> Void) {
        for week in weeks.indices {
            if let index = weeks[week].sessions.firstIndex(where: { $0.id == id }) {
                change(&weeks[week].sessions[index])
                return
            }
        }
    }
}

extension SessionStructure {
    /// The index of the main set: the first repeat that contains work.
    private var mainSetIndex: Int? {
        blocks.firstIndex { if case .repeated = $0 { $0.flattened.contains { $0.role == .work } } else { false } }
    }

    /// Reps in the main set. For sets of reps, the reps in each set.
    public var mainSetReps: Int? {
        guard let index = mainSetIndex, case .repeated(let count, let inner, _) = blocks[index] else { return nil }
        if case .repeated(let innerCount, _, _)? = inner.first, inner.count == 1 { return innerCount }
        return count
    }

    /// The structure with `delta` reps in the main set, or `nil` if that goes below `minimum`.
    func withMainSetReps(delta: Int, minimum: Int) -> SessionStructure? {
        guard let index = mainSetIndex, case .repeated(let count, let inner, let rest) = blocks[index] else { return nil }
        var copy = self
        if case .repeated(let innerCount, let innerBlocks, let innerRest)? = inner.first, inner.count == 1 {
            guard innerCount + delta >= minimum else { return nil }
            copy.blocks[index] = .repeated(count: count, blocks: [.repeated(count: innerCount + delta, blocks: innerBlocks, restBetween: innerRest)], restBetween: rest)
        } else {
            guard count + delta >= minimum else { return nil }
            copy.blocks[index] = .repeated(count: count + delta, blocks: inner, restBetween: rest)
        }
        return copy
    }

    /// The structure with longer recovery between main-set reps, or `nil` if there is no
    /// recovery between reps. For sets of reps, the rest between reps inside each set grows.
    func withMainSetRecovery(extraSeconds: Int) -> SessionStructure? {
        guard let index = mainSetIndex, case .repeated(let count, let inner, let rest) = blocks[index] else { return nil }
        func longer(_ step: SessionStep?) -> SessionStep? {
            guard var step, case .time(let seconds) = step.measure else { return nil }
            step.measure = .time(seconds: seconds + extraSeconds)
            return step
        }
        var copy = self
        if case .repeated(let innerCount, let innerBlocks, let innerRest)? = inner.first, inner.count == 1 {
            guard let innerLonger = longer(innerRest) else { return nil }
            copy.blocks[index] = .repeated(count: count, blocks: [.repeated(count: innerCount, blocks: innerBlocks, restBetween: innerLonger)], restBetween: rest)
        } else {
            guard let restLonger = longer(rest) else { return nil }
            copy.blocks[index] = .repeated(count: count, blocks: inner, restBetween: restLonger)
        }
        return copy.steps == steps ? nil : copy
    }
}
