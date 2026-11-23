import Foundation

/// The archetype a hard-session slot uses in each phase of the block.
public struct SlotGuidance: Hashable, Codable, Sendable {
    public var base: Archetype
    public var build: Archetype
    public var peak: Archetype

    public init(base: Archetype, build: Archetype, peak: Archetype) {
        self.base = base
        self.build = build
        self.peak = peak
    }

    public subscript(phase: Phase) -> Archetype {
        switch phase {
        case .base: base
        case .build: build
        case .peak: peak
        }
    }
}

/// The choices a coach may make inside the frame the rules set (docs/ARCHITECTURE.md §4.1).
///
/// AI proposes, rules decide: `RuleBasedPlanner` validates every choice, replaces any the rules
/// don't allow with the rules' own, and clamps every number. A guidance value can make a plan
/// different, never unsafe.
public struct PlanGuidance: Hashable, Codable, Sendable {
    /// For each hard-session slot, in order, the archetype per phase.
    public var hardSlots: [SlotGuidance]
    /// The minutes for each week's easy sessions, in week order. Missing weeks hold the last value.
    public var easyMinutes: [Int]

    public init(hardSlots: [SlotGuidance], easyMinutes: [Int]) {
        self.hardSlots = hardSlots
        self.easyMinutes = easyMinutes
    }
}

/// What the rules fix before any coach choice: the block's length, phases, lighter weeks, days,
/// and the options open to a coach. A coach plans inside this frame.
public struct PlanFrame: Hashable, Sendable {
    public struct Week: Hashable, Sendable {
        public let index: Int
        public let phase: Phase
        public let isLighter: Bool
    }

    public let goal: TrainingGoal
    public let level: TrainingLevel
    public let weeks: [Week]
    public let sessionsPerWeek: Int
    /// Zero when intensity is capped for health or sessions are too short for intervals.
    public let hardSessionsPerWeek: Int
    public let maxSessionMinutes: Int
    public let mode: CardioMode
    public let isIntensityCapped: Bool
    /// Whole weeks from the start to the event, when the goal is an event.
    public let weeksToEvent: Int?
    /// The archetypes a hard slot may use in each phase.
    public let options: [Phase: [Archetype]]
    /// Easy-session minutes the rules accept in any week.
    public let easyMinutesRange: ClosedRange<Int>
    /// The most easy minutes the first week may have: the plan starts where the athlete is.
    public let firstWeekEasyMinutes: Int
    /// The plan the rules would build on their own.
    public let defaults: PlanGuidance
}

/// How a coach wants easy sessions to grow across the block. Code turns it into minutes, so no
/// model does arithmetic.
public enum EasyProgression: String, CaseIterable, Codable, Sendable {
    /// Same easy minutes all block.
    case hold
    /// About 5% more each normal week.
    case gradual
    /// About 10% more each normal week, the most the rules allow.
    case steady

    var weeklyIncrease: Double {
        switch self {
        case .hold: 0
        case .gradual: 0.05
        case .steady: TrainingRules.maxWeeklyVolumeIncrease
        }
    }

    /// Easy minutes per week in the frame. Lighter weeks repeat the last normal week here; the
    /// planner cuts them.
    public func minutes(in frame: PlanFrame) -> [Int] {
        var current = frame.firstWeekEasyMinutes
        var minutes: [Int] = []
        for week in frame.weeks {
            if week.index > 0, !week.isLighter {
                let next = Int(Double(current) * (1 + weeklyIncrease))
                current = min(max(current, next), frame.easyMinutesRange.upperBound)
            }
            minutes.append(current)
        }
        return minutes
    }
}

extension PlanFrame {
    /// Whether a hard slot may use `archetype` in `phase`, given the slot's previous phase.
    public func allows(_ archetype: Archetype, in phase: Phase, after previous: Archetype?) -> Bool {
        (options[phase] ?? []).contains(archetype) || (phase != .base && archetype == previous)
    }

    /// Whether every choice in a slot is allowed.
    public func allows(_ slot: SlotGuidance) -> Bool {
        allows(slot.base, in: .base, after: nil)
            && allows(slot.build, in: .build, after: slot.base)
            && allows(slot.peak, in: .peak, after: slot.build)
    }

    /// The hard slots the planner will use for a proposal: one per hard session, each choice the
    /// rules don't allow replaced by theirs. Also returns how many choices were replaced.
    public func resolve(_ proposed: [SlotGuidance]) -> (slots: [SlotGuidance], replaced: Int) {
        var replaced = 0
        let slots = defaults.hardSlots.indices.map { index in
            let resolved = Ladder.resolve(proposed[safe: index], fallback: defaults.hardSlots[index], level: level)
            replaced += resolved.replaced
            return resolved.slot
        }
        return (slots, replaced)
    }
}
