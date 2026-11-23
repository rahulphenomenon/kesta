import Foundation

/// What a step is for.
public enum StepRole: String, Codable, Sendable {
    case warmUp
    case work
    case recovery
    case coolDown
}

/// How a step ends.
public enum StepMeasure: Hashable, Codable, Sendable {
    case time(seconds: Int)
    case distance(meters: Int)
    /// Until the athlete taps Next.
    case open
}

/// One step of a session: a role, how long, and how hard.
public struct SessionStep: Hashable, Codable, Sendable {
    public var role: StepRole
    public var measure: StepMeasure
    public var effort: EffortLevel

    public init(_ role: StepRole, _ measure: StepMeasure, _ effort: EffortLevel) {
        self.role = role
        self.measure = measure
        self.effort = effort
    }

    public static func minutes(_ role: StepRole, _ minutes: Double, _ effort: EffortLevel) -> SessionStep {
        SessionStep(role, .time(seconds: Int((minutes * 60).rounded())), effort)
    }

    public static func seconds(_ role: StepRole, _ seconds: Int, _ effort: EffortLevel) -> SessionStep {
        SessionStep(role, .time(seconds: seconds), effort)
    }

    /// Duration for time-based steps; zero for distance and open steps.
    public var seconds: Int {
        if case .time(let seconds) = measure { seconds } else { 0 }
    }
}

/// The interval grammar: a tree, so sets of reps are first-class (docs/ARCHITECTURE.md §3).
public indirect enum SessionBlock: Hashable, Codable, Sendable {
    case step(SessionStep)
    /// `count` repeats of `blocks`, with `restBetween` after every repeat except the last.
    case repeated(count: Int, blocks: [SessionBlock], restBetween: SessionStep?)

    /// The steps in order, with repeats expanded.
    public var flattened: [SessionStep] {
        switch self {
        case .step(let step):
            return [step]
        case .repeated(let count, let blocks, let rest):
            var steps: [SessionStep] = []
            for index in 0..<count {
                steps += blocks.flatMap(\.flattened)
                if let rest, index < count - 1 { steps.append(rest) }
            }
            return steps
        }
    }
}

/// A complete session.
public struct SessionStructure: Hashable, Codable, Sendable {
    public var blocks: [SessionBlock]

    public init(_ blocks: [SessionBlock]) {
        self.blocks = blocks
    }

    public var steps: [SessionStep] { blocks.flatMap(\.flattened) }

    public var totalSeconds: Int { steps.map(\.seconds).reduce(0, +) }

    public var totalMinutes: Int { Int((Double(totalSeconds) / 60).rounded(.up)) }

    /// Time at Hard or Very hard, for the 80/20 split and progression limits.
    public var hardSeconds: Int { steps.filter { $0.effort.isHard }.map(\.seconds).reduce(0, +) }

    public var peakEffort: EffortLevel { steps.map(\.effort).max() ?? .recovery }
}
