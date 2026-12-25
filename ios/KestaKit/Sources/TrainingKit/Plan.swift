import Foundation

/// A phase of a training block (docs/TRAINING.md §4).
public enum Phase: String, Codable, Sendable {
    case base
    case build
    case peak
}

public enum PlannedStatus: String, Codable, Sendable {
    case planned
    case completed
    case skipped
}

/// One session on the calendar.
public struct PlannedSession: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// The start of the day the session is planned for.
    public var date: Date
    public var archetype: Archetype
    public var mode: CardioMode
    public var structure: SessionStructure
    public var status: PlannedStatus
    /// For a fitness test, which test. The athlete can change it to suit the equipment they have.
    public var benchmark: BenchmarkTest?
    /// For a workout the athlete built, the name they gave it.
    public var customName: String?

    public init(id: UUID = UUID(), date: Date, archetype: Archetype, mode: CardioMode, structure: SessionStructure, status: PlannedStatus = .planned, benchmark: BenchmarkTest? = nil, customName: String? = nil) {
        self.customName = customName
        self.id = id
        self.date = date
        self.archetype = archetype
        self.mode = mode
        self.structure = structure
        self.status = status
        self.benchmark = benchmark
    }

    public var isHard: Bool { structure.peakEffort.isHard }
}

public struct PlanWeek: Identifiable, Hashable, Codable, Sendable {
    public var index: Int
    public var phase: Phase
    public var isLighter: Bool
    public var sessions: [PlannedSession]

    public var id: Int { index }

    public init(index: Int, phase: Phase, isLighter: Bool, sessions: [PlannedSession]) {
        self.index = index
        self.phase = phase
        self.isLighter = isLighter
        self.sessions = sessions
    }

    public var hardSeconds: Int { sessions.map(\.structure.hardSeconds).reduce(0, +) }
    /// Hard seconds from training sessions only: fitness tests measure, they don't progress.
    public var trainingHardSeconds: Int { sessions.filter { $0.benchmark == nil }.map(\.structure.hardSeconds).reduce(0, +) }
    public var totalSeconds: Int { sessions.map(\.structure.totalSeconds).reduce(0, +) }
}

/// A 6–12 week block toward a VO2 max target.
public struct TrainingBlock: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var goal: TrainingGoal
    public var startDate: Date
    public var level: TrainingLevel
    public var startingFitness: FitnessEstimate
    /// A target, not a promise (docs/TRAINING.md §5). Set by rules, never by AI.
    public var targetVO2Max: Double
    public var weeks: [PlanWeek]
    public var revision: Int
    /// Until this time, only easy sessions: the athlete reported pain or feeling unwell (§6).
    /// Plan edits keep to it too.
    public var easyOnlyUntil: Date?

    public init(
        id: UUID = UUID(),
        goal: TrainingGoal,
        startDate: Date,
        level: TrainingLevel,
        startingFitness: FitnessEstimate,
        targetVO2Max: Double,
        weeks: [PlanWeek],
        revision: Int = 1,
        easyOnlyUntil: Date? = nil
    ) {
        self.id = id
        self.goal = goal
        self.startDate = startDate
        self.level = level
        self.startingFitness = startingFitness
        self.targetVO2Max = targetVO2Max
        self.weeks = weeks
        self.revision = revision
        self.easyOnlyUntil = easyOnlyUntil
    }

    public var sessions: [PlannedSession] { weeks.flatMap(\.sessions) }

    public var endDate: Date? { weeks.last?.sessions.last?.date }
}

/// Something the athlete should know about how the plan was fitted to them.
public enum PlanNote: Hashable, Codable, Sendable {
    /// A health-screen answer capped intensity at Steady until medical clearance.
    case intensityCappedForHealth
    /// Age or the health screen started the plan at the beginner level.
    case startedAtBeginnerForSafety
    /// The longest session that fits is too short for interval sessions (warm-up and cool-down
    /// included); hard days became easy sessions instead of being crammed in.
    case sessionTooShortForIntervals(minimumMinutes: Int)
    /// Fewer days are available than the level's minimum.
    case fewerDaysThanRecommended(recommended: Int)
}

public struct PlanResult: Hashable, Sendable {
    public var block: TrainingBlock
    public var notes: [PlanNote]
    /// How many coach choices the rules replaced or clamped. Zero without guidance.
    public var adjustedChoices: Int

    public init(block: TrainingBlock, notes: [PlanNote], adjustedChoices: Int = 0) {
        self.block = block
        self.notes = notes
        self.adjustedChoices = adjustedChoices
    }
}
