import Foundation

/// The deterministic training rules (docs/TRAINING.md). Everything that must be safe regardless
/// of what any model says lives here.
public enum TrainingRules {
    /// Kesta is for adults only (§6).
    public static let minimumAge = 18

    /// Over this age, plans start at the beginner gate regardless of self-declared level (§6).
    public static let beginnerGateAge = 65

    /// Weekly hard minutes rise by at most about 15% a week (§4).
    public static let maxWeeklyHardIncrease = 0.15

    /// Total weekly volume rises by at most about 10% a week (§4). Applied to easy sessions;
    /// hard sessions follow the hard-minute limit.
    public static let maxWeeklyVolumeIncrease = 0.10

    /// The shortest easy session worth scheduling (§2: easy aerobic is 20–60 minutes).
    public static let minimumEasyMinutes = 20

    /// A lighter week every 4th week cuts easy volume by 30–40% (§4); Kesta uses 35%.
    public static let lighterWeekVolume = 0.65

    /// The level the plan uses: self-declared, gated down for age and health (§6). Coming back
    /// from a break starts one level gentler than the current routine suggests.
    public static func effectiveLevel(for profile: AthleteProfile, on date: Date) -> TrainingLevel {
        let declared = profile.current.suggestedLevel
        if profile.age(on: date) > beginnerGateAge || (profile.health.hasFlag && !profile.health.clearedByDoctor) {
            return .beginner
        }
        if profile.goal == .comeBack {
            return TrainingLevel(rawValue: declared.rawValue - 1) ?? .beginner
        }
        return declared
    }

    /// Block length in weeks for this athlete: fitted to the event when there is one (6–12
    /// weeks), otherwise the level's standard length (§4).
    public static func blockWeeks(for profile: AthleteProfile, level: TrainingLevel, startingOn start: Date, calendar: Calendar) -> Int {
        guard profile.goal == .trainForEvent, let event = profile.eventDate else { return blockWeeks(for: level) }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: event)).day ?? 0
        return (days / 7).clamped(to: 6...12)
    }

    /// The highest effort the plan may prescribe. Any health-screen flag caps it at Steady until
    /// the athlete confirms medical clearance (§6).
    public static func intensityCap(for profile: AthleteProfile) -> EffortLevel {
        profile.health.hasFlag && !profile.health.clearedByDoctor ? .steady : .veryHard
    }

    /// Sessions per week for a level (§3).
    public static func sessionsPerWeek(for level: TrainingLevel) -> ClosedRange<Int> {
        switch level {
        case .beginner: 2...3
        case .intermediate: 3...4
        case .advanced: 4...6
        }
    }

    /// Hard sessions (Hard or Very hard work) per week for a level (§3).
    public static func hardSessionsPerWeek(for level: TrainingLevel) -> Int {
        switch level {
        case .beginner: 1
        case .intermediate, .advanced: 2
        }
    }

    /// Block length in weeks, within the 6–12 week range (§4).
    public static func blockWeeks(for level: TrainingLevel) -> Int {
        switch level {
        case .beginner: 8
        case .intermediate: 10
        case .advanced: 12
        }
    }

    /// The block's VO2 max target: about +1.5 to +4 ml/kg/min over 8–12 weeks, larger for less
    /// trained athletes (§5). Shown as a target, not a promise.
    public static func targetVO2Max(starting: Double, level: TrainingLevel, weeks: Int) -> Double {
        let twelveWeekGain: Double = switch level {
        case .beginner: 4.0
        case .intermediate: 2.75
        case .advanced: 1.5
        }
        let gain = (twelveWeekGain * Double(weeks) / 12).clamped(to: 1.5...4.0)
        return ((starting + gain) * 10).rounded() / 10
    }

    /// Lowers any step above `cap` to `cap`. The last line of defence for every session,
    /// whoever composed it.
    public static func clamp(_ structure: SessionStructure, to cap: EffortLevel) -> SessionStructure {
        SessionStructure(structure.blocks.map { clamp($0, to: cap) })
    }

    private static func clamp(_ block: SessionBlock, to cap: EffortLevel) -> SessionBlock {
        switch block {
        case .step(var step):
            step.effort = min(step.effort, cap)
            return .step(step)
        case .repeated(let count, let blocks, let rest):
            var clampedRest = rest
            if let effort = rest?.effort { clampedRest?.effort = min(effort, cap) }
            return .repeated(count: count, blocks: blocks.map { clamp($0, to: cap) }, restBetween: clampedRest)
        }
    }
}
