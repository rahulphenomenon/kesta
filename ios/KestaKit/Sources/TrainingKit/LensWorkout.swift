import Foundation

// The workout a SPECS Lens runs for one machine (docs/ARCHITECTURE.md §6, step 4). The app
// writes it to `lenses/{lensUid}/workouts/{machine}`; the Lens checks the same bounds again on
// read and computes zones from `hrMaxBpm` and the levels with the TRAINING.md §1 table.

/// A machine station on the Lens.
public enum LensMachine: String, CaseIterable, Codable, Sendable {
    case bike
    case crossTrainer
    case treadmill

    /// The station a session on `mode` runs at, or `nil` when the Lens has none for it.
    public init?(mode: CardioMode) {
        switch mode {
        case .indoorBike, .airBike: self = .bike
        case .elliptical: self = .crossTrainer
        case .treadmill: self = .treadmill
        case .outdoorRun, .outdoorRide, .rower, .skiErg, .walkHike, .swim: return nil
        }
    }
}

/// One interval as the Lens runs it: time only, one effort level.
public struct LensInterval: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case warmup
        case work
        case rest
        case cooldown
    }

    public var name: String
    public var kind: Kind
    public var durationSec: Int
    public var lowLevel: Int
    public var highLevel: Int

    public init(name: String, kind: Kind, durationSec: Int, lowLevel: Int, highLevel: Int) {
        self.name = name
        self.kind = kind
        self.durationSec = durationSec
        self.lowLevel = lowLevel
        self.highLevel = highLevel
    }
}

/// A workout for one Lens station, built from a planned session by `TrainingRules.lensWorkout`.
public struct LensWorkout: Hashable, Codable, Sendable {
    public enum HeartRateMaxSource: String, Codable, Sendable {
        case measured
        case estimated
    }

    public static let schemaVersion = 1

    public var machine: LensMachine
    public var title: String
    /// The TRAINING.md §2 ID, such as `norwegian_4x4`.
    public var archetype: String
    public var hrMaxBpm: Int
    public var hrMaxSource: HeartRateMaxSource
    public var intervals: [LensInterval]
    /// The planned session this workout came from. Kept on the iPhone, never sent.
    public var plannedSessionID: UUID

    public init(machine: LensMachine, title: String, archetype: String, hrMaxBpm: Int, hrMaxSource: HeartRateMaxSource, intervals: [LensInterval], plannedSessionID: UUID) {
        self.machine = machine
        self.title = title
        self.archetype = archetype
        self.hrMaxBpm = hrMaxBpm
        self.hrMaxSource = hrMaxSource
        self.intervals = intervals
        self.plannedSessionID = plannedSessionID
    }
}

/// Why a planned session can't go to the Lens. The station then shows its demo workout.
public enum LensWorkoutError: Error, Hashable, Sendable {
    /// The session's mode has no Lens station.
    case noStation
    /// A fitness test, or a step measured by distance or ended by tapping Next. The Lens runs
    /// time only.
    case notTimed
    /// More intervals than the Lens takes.
    case tooManyIntervals(Int)
    /// A step shorter than the Lens's minimum interval.
    case stepTooShort(seconds: Int)
    /// HRmax outside the range the Lens accepts.
    case heartRateMaxOutOfRange(Int)
    case empty
}

extension TrainingRules {
    /// The Lens's bounds (they match `firebase/firestore.rules` and the Lens's own check).
    public static let lensMaxIntervals = 40
    public static let lensIntervalSeconds = 10...3600
    public static let lensHeartRateMax = 100...230
    public static let lensMaxTitleLength = 40

    /// The next session to send to a Lens station: the first planned session on or after the
    /// day of `date` whose mode runs at `machine`. Missed sessions are never made up (§4).
    public static func nextLensSession(for machine: LensMachine, in block: TrainingBlock, from date: Date, calendar: Calendar = .current) -> PlannedSession? {
        let day = calendar.startOfDay(for: date)
        return block.sessions
            .filter { $0.status == .planned && $0.date >= day && LensMachine(mode: $0.mode) == machine }
            .min { $0.date < $1.date }
    }

    /// The Lens workout for `session`, or why it can't be sent.
    ///
    /// The session is clamped to the athlete's intensity cap first, so a health flag holds on the
    /// glasses too. Each step becomes one interval at its effort level; a step over an hour is
    /// split into equal parts. Steps measured by distance or ended by tapping Next are refused,
    /// as are fitness tests.
    public static func lensWorkout(for session: PlannedSession, profile: AthleteProfile, title: String, on date: Date) -> Result<LensWorkout, LensWorkoutError> {
        guard let machine = LensMachine(mode: session.mode) else { return .failure(.noStation) }
        guard session.benchmark == nil, session.archetype != .benchmark else { return .failure(.notTimed) }

        let structure = clamp(session.structure, to: intensityCap(for: profile))
        var intervals: [LensInterval] = []
        var counts: [LensInterval.Kind: Int] = [:]
        for step in structure.steps {
            guard case .time(let seconds) = step.measure else { return .failure(.notTimed) }
            guard seconds >= lensIntervalSeconds.lowerBound else { return .failure(.stepTooShort(seconds: seconds)) }
            let kind = LensInterval.Kind(step.role)
            for part in split(seconds) {
                counts[kind, default: 0] += 1
                intervals.append(LensInterval(
                    name: kind.intervalName(number: counts[kind, default: 1]),
                    kind: kind,
                    durationSec: part,
                    lowLevel: step.effort.rawValue,
                    highLevel: step.effort.rawValue
                ))
            }
        }
        guard !intervals.isEmpty else { return .failure(.empty) }
        guard intervals.count <= lensMaxIntervals else { return .failure(.tooManyIntervals(intervals.count)) }

        let hrMax = profile.hrMax?.value ?? Formulas.tanakaHRMax(age: profile.age(on: date))
        guard lensHeartRateMax.contains(hrMax) else { return .failure(.heartRateMaxOutOfRange(hrMax)) }
        let measured = if case .measured? = profile.hrMax?.provenance { true } else { false }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(LensWorkout(
            machine: machine,
            title: String(trimmed.prefix(lensMaxTitleLength)),
            archetype: session.archetype.trainingID,
            hrMaxBpm: hrMax,
            hrMaxSource: measured ? .measured : .estimated,
            intervals: intervals,
            plannedSessionID: session.id
        ))
    }

    /// `seconds` in equal parts of at most an hour; the first parts take any remainder.
    static func split(_ seconds: Int) -> [Int] {
        let limit = lensIntervalSeconds.upperBound
        let parts = (seconds + limit - 1) / limit
        guard parts > 1 else { return [seconds] }
        let base = seconds / parts
        let remainder = seconds % parts
        return (0..<parts).map { base + ($0 < remainder ? 1 : 0) }
    }
}

extension LensInterval.Kind {
    init(_ role: StepRole) {
        switch role {
        case .warmUp: self = .warmup
        case .work: self = .work
        case .recovery: self = .rest
        case .coolDown: self = .cooldown
        }
    }

    /// The Lens's own interval names: "Warm-up", "Work 1", "Rest 1", "Cool-down".
    func intervalName(number: Int) -> String {
        switch self {
        case .warmup: "Warm-up"
        case .work: "Work \(number)"
        case .rest: "Rest \(number)"
        case .cooldown: "Cool-down"
        }
    }
}

extension Archetype {
    /// The archetype's ID in docs/TRAINING.md §2.
    public var trainingID: String {
        switch self {
        case .easyAerobic: "easy_aerobic"
        case .longAerobic: "long_aerobic"
        case .tempo: "tempo"
        case .norwegian4x4: "norwegian_4x4"
        case .longIntervals: "long_intervals"
        case .shortIntervals: "short_intervals"
        case .ronnestad30_15: "ronnestad_30_15"
        case .hills: "hills"
        case .sprintIntervals: "sprint_intervals"
        case .benchmark: "benchmark"
        case .custom: "custom"
        }
    }
}
