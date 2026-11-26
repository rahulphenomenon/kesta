import Foundation

/// The session library. Sessions are composed only from these, with parameters inside the
/// stated ranges (docs/TRAINING.md §2).
public enum Archetype: String, CaseIterable, Codable, Sendable {
    case easyAerobic
    /// The week's long easy session, on the athlete's long day.
    case longAerobic
    case tempo
    case norwegian4x4
    case longIntervals
    case shortIntervals
    case ronnestad30_15
    case hills
    case sprintIntervals
    case benchmark
    /// A workout the athlete built (`CustomWorkout`). Never chosen by the planner or a model.
    case custom

    /// The lowest level allowed to do this archetype.
    public var minimumLevel: TrainingLevel {
        switch self {
        case .easyAerobic, .longAerobic, .tempo, .norwegian4x4, .benchmark, .custom: .beginner
        case .longIntervals, .shortIntervals, .hills: .intermediate
        case .ronnestad30_15, .sprintIntervals: .advanced
        }
    }

    /// Whether this archetype includes Hard or Very hard work.
    public var isHard: Bool {
        switch self {
        case .easyAerobic, .longAerobic, .tempo, .benchmark: false
        // A built workout is as hard as its steps; see `PlannedSession.isHard`.
        case .custom: false
        default: true
        }
    }
}

/// Builds sessions from archetype parameters. Every builder clamps its parameters to the
/// archetype's published range, so an out-of-range request can't produce an unsafe session.
public enum SessionBuilder {
    /// Hard-session warm-up: at least 8 minutes, ending with short pickups (§2).
    public static let warmUp: [SessionBlock] = [
        .step(.minutes(.warmUp, 6, .easy)),
        .repeated(count: 2, blocks: [.step(.seconds(.warmUp, 20, .steady))], restBetween: .seconds(.warmUp, 40, .easy)),
        .step(.seconds(.warmUp, 40, .easy)),
    ]

    /// Hard-session cool-down: at least 5 minutes (§2).
    public static let coolDown: [SessionBlock] = [.step(.minutes(.coolDown, 5, .recovery))]

    public static func easyAerobic(minutes: Int) -> SessionStructure {
        let minutes = minutes.clamped(to: 20...60)
        return SessionStructure([.step(.minutes(.work, Double(minutes), .easy))])
    }

    /// The long easy session: 30–90 minutes at Easy.
    public static func longAerobic(minutes: Int) -> SessionStructure {
        SessionStructure([.step(.minutes(.work, Double(minutes.clamped(to: 30...90)), .easy))])
    }

    public static func tempo(reps: Int, workMinutes: Int, recoveryMinutes: Int) -> SessionStructure {
        let work = SessionStep.minutes(.work, Double(workMinutes.clamped(to: 8...15)), .steady)
        let rest = SessionStep.minutes(.recovery, Double(recoveryMinutes.clamped(to: 2...3)), .easy)
        return SessionStructure(warmUp + [.repeated(count: reps.clamped(to: 2...3), blocks: [.step(work)], restBetween: rest)] + coolDown)
    }

    /// 4 × 4: four-minute reps at Hard with three minutes' active recovery.
    /// Helgerud J et al. Med Sci Sports Exerc. 2007;39(4):665–671.
    public static func norwegian4x4(reps: Int) -> SessionStructure {
        let work = SessionStep.minutes(.work, 4, .hard)
        let rest = SessionStep.minutes(.recovery, 3, .easy)
        return SessionStructure(warmUp + [.repeated(count: reps.clamped(to: 2...4), blocks: [.step(work)], restBetween: rest)] + coolDown)
    }

    public static func longIntervals(reps: Int, workMinutes: Int, recoveryMinutes: Int) -> SessionStructure {
        let work = SessionStep.minutes(.work, Double(workMinutes.clamped(to: 3...5)), .hard)
        let rest = SessionStep.minutes(.recovery, Double(recoveryMinutes.clamped(to: 2...3)), .easy)
        return SessionStructure(warmUp + [.repeated(count: reps.clamped(to: 3...6), blocks: [.step(work)], restBetween: rest)] + coolDown)
    }

    /// 30/30s: 30 seconds Very hard, 30 seconds easy, in one or two sets.
    public static func shortIntervals(reps: Int, sets: Int) -> SessionStructure {
        let rep = SessionBlock.repeated(
            count: reps.clamped(to: 8...20),
            blocks: [.step(.seconds(.work, 30, .veryHard))],
            restBetween: .seconds(.recovery, 30, .recovery)
        )
        let setRest = SessionStep.minutes(.recovery, 3, .easy)
        return SessionStructure(warmUp + [.repeated(count: sets.clamped(to: 1...2), blocks: [rep], restBetween: setRest)] + coolDown)
    }

    /// 30/15s: three sets of 10–13 reps, three minutes between sets.
    /// Rønnestad BR et al. Scand J Med Sci Sports. 2015;25(2):143–151.
    public static func ronnestad30_15(repsPerSet: Int) -> SessionStructure {
        let rep = SessionBlock.repeated(
            count: repsPerSet.clamped(to: 10...13),
            blocks: [.step(.seconds(.work, 30, .veryHard))],
            restBetween: .seconds(.recovery, 15, .recovery)
        )
        return SessionStructure(warmUp + [.repeated(count: 3, blocks: [rep], restBetween: .minutes(.recovery, 3, .easy))] + coolDown)
    }

    public static func hills(reps: Int, workSeconds: Int) -> SessionStructure {
        let work = SessionStep.seconds(.work, workSeconds.clamped(to: 45...90), .hard)
        // Walk or jog back down: about one and a half times the climb.
        let rest = SessionStep.seconds(.recovery, Int(Double(workSeconds.clamped(to: 45...90)) * 1.5), .recovery)
        return SessionStructure(warmUp + [.repeated(count: reps.clamped(to: 6...10), blocks: [.step(work)], restBetween: rest)] + coolDown)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
