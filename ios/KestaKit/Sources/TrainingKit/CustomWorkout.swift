import Foundation

// Workouts the athlete builds: a warm-up, a main set (one continuous effort or reps), and a
// cool-down, on one machine. The athlete chooses; the rules still decide what's safe
// (docs/TRAINING.md §2 warm-up and cool-down minimums, §6 health cap and level gates), and say
// what they changed.

/// A workout the athlete built, kept in their library.
public struct CustomWorkout: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var mode: CardioMode
    public var warmUpMinutes: Int
    public var main: MainSet
    public var coolDownMinutes: Int
    public var updatedAt: Date

    public enum MainSet: Hashable, Codable, Sendable {
        /// One steady effort, such as 45 minutes Easy for zone 2.
        case continuous(minutes: Int, effort: EffortLevel)
        case intervals(Intervals)
    }

    /// Reps of work and recovery, optionally in sets with a longer rest between them.
    public struct Intervals: Hashable, Codable, Sendable {
        public var reps: Int
        public var workSeconds: Int
        public var workEffort: EffortLevel
        /// Zero for no recovery between reps.
        public var recoverySeconds: Int
        public var recoveryEffort: EffortLevel
        public var sets: Int
        public var setRestSeconds: Int

        public init(reps: Int, workSeconds: Int, workEffort: EffortLevel, recoverySeconds: Int, recoveryEffort: EffortLevel = .easy, sets: Int = 1, setRestSeconds: Int = 180) {
            self.reps = reps
            self.workSeconds = workSeconds
            self.workEffort = workEffort
            self.recoverySeconds = recoverySeconds
            self.recoveryEffort = recoveryEffort
            self.sets = sets
            self.setRestSeconds = setRestSeconds
        }
    }

    public init(id: UUID = UUID(), name: String, mode: CardioMode, warmUpMinutes: Int, main: MainSet, coolDownMinutes: Int, updatedAt: Date = .now) {
        self.id = id
        self.name = name
        self.mode = mode
        self.warmUpMinutes = warmUpMinutes
        self.main = main
        self.coolDownMinutes = coolDownMinutes
        self.updatedAt = updatedAt
    }

    /// The ranges the builder offers. Values outside them are brought inside by `limited`.
    public enum Limits {
        public static let warmUpMinutes = 0...30
        public static let coolDownMinutes = 0...30
        public static let continuousMinutes = 5...180
        public static let reps = 1...30
        public static let workSeconds = 10...1800
        public static let recoverySeconds = 0...600
        public static let sets = 1...5
        public static let setRestSeconds = 60...600
        /// Recovery is for recovering: never above Steady.
        public static let recoveryEfforts: ClosedRange<EffortLevel> = .recovery ... .steady
        public static let nameLength = 40
    }

    /// The workout with every value inside `Limits`.
    public var limited: CustomWorkout {
        var copy = self
        copy.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.nameLength))
        copy.warmUpMinutes = warmUpMinutes.clamped(to: Limits.warmUpMinutes)
        copy.coolDownMinutes = coolDownMinutes.clamped(to: Limits.coolDownMinutes)
        switch main {
        case .continuous(let minutes, let effort):
            copy.main = .continuous(minutes: minutes.clamped(to: Limits.continuousMinutes), effort: effort)
        case .intervals(var set):
            set.reps = set.reps.clamped(to: Limits.reps)
            set.workSeconds = set.workSeconds.clamped(to: Limits.workSeconds)
            set.recoverySeconds = set.recoverySeconds.clamped(to: Limits.recoverySeconds)
            set.recoveryEffort = set.recoveryEffort.clamped(to: Limits.recoveryEfforts)
            set.sets = set.sets.clamped(to: Limits.sets)
            set.setRestSeconds = set.setRestSeconds.clamped(to: Limits.setRestSeconds)
            copy.main = .intervals(set)
        }
        return copy
    }

    /// The hardest effort the main set asks for.
    public var peakEffort: EffortLevel {
        switch main {
        case .continuous(_, let effort): effort
        case .intervals(let set): max(set.workEffort, set.recoveryEffort)
        }
    }
}

/// What the rules changed in a workout the athlete built, said back to them.
public enum WorkoutAdjustment: Hashable, Sendable {
    /// Hard work needs a warm-up of at least this many minutes (§2).
    case warmUpLengthened(toMinutes: Int)
    /// Hard work needs a cool-down of at least this many minutes (§2).
    case coolDownLengthened(toMinutes: Int)
    /// A health-screen answer caps effort until medical clearance (§6).
    case effortCapped(at: EffortLevel)
    /// Very hard reps open up from the intermediate level (§2 level gates, §6).
    case veryHardEased
}

/// A built workout after the rules: the session to run, and what changed.
public struct CheckedWorkout: Hashable, Sendable {
    public var workout: CustomWorkout
    public var structure: SessionStructure
    public var adjustments: [WorkoutAdjustment]
}

extension TrainingRules {
    /// The shortest warm-up before Hard or Very hard work (§2).
    public static let minimumHardWarmUpMinutes = 8
    /// The shortest cool-down after Hard or Very hard work (§2).
    public static let minimumHardCoolDownMinutes = 5

    /// Applies the rules to a workout the athlete built: values inside the builder's limits,
    /// the health cap, the level gate for Very hard reps, and the warm-up and cool-down
    /// minimums when the work is hard.
    public static func check(_ workout: CustomWorkout, for profile: AthleteProfile, on date: Date) -> CheckedWorkout {
        var workout = workout.limited
        var adjustments: [WorkoutAdjustment] = []

        let cap = intensityCap(for: profile)
        let beginner = effectiveLevel(for: profile, on: date) == .beginner
        func allowed(_ effort: EffortLevel) -> EffortLevel {
            var effort = effort
            if effort > cap {
                effort = cap
                if !adjustments.contains(.effortCapped(at: cap)) { adjustments.append(.effortCapped(at: cap)) }
            }
            if beginner, effort == .veryHard {
                effort = .hard
                if !adjustments.contains(.veryHardEased) { adjustments.append(.veryHardEased) }
            }
            return effort
        }
        switch workout.main {
        case .continuous(let minutes, let effort):
            workout.main = .continuous(minutes: minutes, effort: allowed(effort))
        case .intervals(var set):
            set.workEffort = allowed(set.workEffort)
            set.recoveryEffort = min(set.recoveryEffort, set.workEffort)
            workout.main = .intervals(set)
        }

        if workout.peakEffort.isHard {
            if workout.warmUpMinutes < minimumHardWarmUpMinutes {
                workout.warmUpMinutes = minimumHardWarmUpMinutes
                adjustments.append(.warmUpLengthened(toMinutes: minimumHardWarmUpMinutes))
            }
            if workout.coolDownMinutes < minimumHardCoolDownMinutes {
                workout.coolDownMinutes = minimumHardCoolDownMinutes
                adjustments.append(.coolDownLengthened(toMinutes: minimumHardCoolDownMinutes))
            }
        }
        return CheckedWorkout(workout: workout, structure: structure(of: workout), adjustments: adjustments)
    }

    /// The session for a workout already checked by the rules.
    static func structure(of workout: CustomWorkout) -> SessionStructure {
        var blocks: [SessionBlock] = []
        let hard = workout.peakEffort.isHard
        if workout.warmUpMinutes > 0 {
            if hard, workout.warmUpMinutes >= minimumHardWarmUpMinutes {
                // Easy, then two short pickups, as the plan's warm-ups do (§2).
                blocks.append(.step(.minutes(.warmUp, Double(workout.warmUpMinutes - 2), .easy)))
                blocks.append(.repeated(count: 2, blocks: [.step(.seconds(.warmUp, 20, .steady))], restBetween: .seconds(.warmUp, 40, .easy)))
                blocks.append(.step(.seconds(.warmUp, 40, .easy)))
            } else {
                blocks.append(.step(.minutes(.warmUp, Double(workout.warmUpMinutes), .easy)))
            }
        }
        switch workout.main {
        case .continuous(let minutes, let effort):
            blocks.append(.step(.minutes(.work, Double(minutes), effort)))
        case .intervals(let set):
            let work = SessionStep.seconds(.work, set.workSeconds, set.workEffort)
            let recovery = set.recoverySeconds > 0 ? SessionStep.seconds(.recovery, set.recoverySeconds, set.recoveryEffort) : nil
            let reps = SessionBlock.repeated(count: set.reps, blocks: [.step(work)], restBetween: recovery)
            if set.sets > 1 {
                blocks.append(.repeated(count: set.sets, blocks: [reps], restBetween: .seconds(.recovery, set.setRestSeconds, .easy)))
            } else {
                blocks.append(reps)
            }
        }
        if workout.coolDownMinutes > 0 {
            blocks.append(.step(.minutes(.coolDown, Double(workout.coolDownMinutes), .recovery)))
        }
        return SessionStructure(blocks)
    }

    /// A checked workout as a session, for today or for a day in the plan.
    public static func session(for checked: CheckedWorkout, on day: Date, calendar: Calendar = .current) -> PlannedSession {
        PlannedSession(
            date: calendar.startOfDay(for: day),
            archetype: .custom,
            mode: checked.workout.mode,
            structure: checked.structure,
            customName: checked.workout.name.isEmpty ? nil : checked.workout.name
        )
    }
}
