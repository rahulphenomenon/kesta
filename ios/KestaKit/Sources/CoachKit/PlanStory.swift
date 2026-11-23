import Foundation
import TrainingKit

/// Says how a plan's hard work changes across the block, from the choices the rules accepted.
/// Written by code, so it's always true to the plan.
enum PlanStory {
    static func progression(slots: [SlotGuidance], frame: PlanFrame) -> String {
        guard !slots.isEmpty else {
            return frame.isIntensityCapped
                ? String(localized: "Every session stays at a comfortable effort for now, building your aerobic base.", bundle: .module, comment: "How the plan builds when health answers limit intensity.")
                : String(localized: "Every session stays at a comfortable effort, building your aerobic base.", bundle: .module, comment: "How the plan builds when sessions are too short for intervals.")
        }
        let phases = [Phase.base, .build, .peak].filter { phase in frame.weeks.contains { $0.phase == phase } }
        // The distinct kinds of hard work in each phase, dropping a phase that adds nothing new.
        var stages: [[Archetype]] = []
        for phase in phases {
            var kinds: [Archetype] = []
            for slot in slots where !kinds.contains(slot[phase]) { kinds.append(slot[phase]) }
            if kinds != stages.last { stages.append(kinds) }
        }
        func list(_ kinds: [Archetype]) -> String { kinds.map(description).formatted(.list(type: .and)) }
        guard stages.count > 1 else {
            return String(localized: "Your hard sessions are \(list(stages[0])), adding repeats as you adapt.", bundle: .module, comment: "How the plan builds when the hard work keeps one form. The argument is a list of session descriptions.")
        }
        // Each later stage names what it brings in, or what it narrows to when it brings nothing new.
        let first = list(stages[0])
        var seen = Set(stages[0])
        let second = stages[1].filter { !seen.contains($0) }
        seen.formUnion(stages[1])
        if stages.count == 2 {
            return second.isEmpty
                ? String(localized: "You start with \(first), then focus on \(list(stages[1])).", bundle: .module, comment: "How the plan builds over two stages, narrowing. Arguments are lists of session descriptions.")
                : String(localized: "You start with \(first), then bring in \(list(second)).", bundle: .module, comment: "How the plan builds over two stages, adding work. Arguments are lists of session descriptions.")
        }
        let third = stages[2].filter { !seen.contains($0) }
        let middle = second.isEmpty
            ? String(localized: "then focus on \(list(stages[1]))", bundle: .module, comment: "Middle of a three-stage plan description, narrowing. The argument is a list of session descriptions.")
            : String(localized: "then bring in \(list(second))", bundle: .module, comment: "Middle of a three-stage plan description, adding work. The argument is a list of session descriptions.")
        let end: String
        if !third.isEmpty {
            end = String(localized: "finish with \(list(third))", bundle: .module, comment: "End of a three-stage plan description, adding work. The argument is a list of session descriptions.")
        } else if stages[2] == second {
            // The last stage keeps only what the middle one brought in: don't name it twice.
            end = String(localized: "make those the focus at the end", bundle: .module, comment: "End of a three-stage plan description, when the final weeks narrow to the work the middle weeks added.")
        } else {
            end = String(localized: "finish on \(list(stages[2]))", bundle: .module, comment: "End of a three-stage plan description, narrowing. The argument is a list of session descriptions.")
        }
        return String(localized: "You start with \(first), \(middle), and \(end).", bundle: .module, comment: "How the plan builds over three stages. Arguments: the first stage's sessions, then the middle and end phrases.")
    }

    private static func description(_ archetype: Archetype) -> String {
        switch archetype {
        case .norwegian4x4: String(localized: "four-minute efforts", bundle: .module, comment: "A 4 × 4 session, in a list of session descriptions.")
        case .longIntervals: String(localized: "longer efforts", bundle: .module, comment: "Long intervals, in a list of session descriptions.")
        case .shortIntervals: String(localized: "short, sharp repeats", bundle: .module, comment: "30/30s, in a list of session descriptions.")
        case .ronnestad30_15: String(localized: "very short repeats with brief rests", bundle: .module, comment: "30/15s, in a list of session descriptions.")
        default: String(localized: "harder efforts", bundle: .module, comment: "Any other hard session, in a list of session descriptions.")
        }
    }
}
