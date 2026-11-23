import Foundation
import TrainingKit

/// The words for a session: its name, why it's in the plan, and how it sounds to VoiceOver.
/// All deterministic, from the session's structure and archetype.
enum SessionCopy {
    /// A session's name in plain coach shorthand, such as "4 × 4 min" or "Easy 30 min".
    static func name(for session: PlannedSession) -> LocalizedStringResource {
        let work = session.structure.steps.filter { $0.role == .work }
        // Duration and effort sit beside the name everywhere it's shown, so the name says what
        // the session is, not how long or how hard.
        guard let first = work.first else { return "Aerobic base" }
        switch session.archetype {
        case .easyAerobic:
            return "Aerobic base"
        case .tempo:
            return "Tempo \(work.count) × \(first.seconds / 60) min"
        case .norwegian4x4, .longIntervals:
            return "\(work.count) × \(first.seconds / 60) min"
        case .shortIntervals:
            return "\(work.count) × 30 s on, 30 s off"
        case .ronnestad30_15:
            return "\(work.count) × 30 s on, 15 s off"
        case .hills:
            return "\(work.count) hill repeats"
        case .sprintIntervals:
            return "\(work.count) sprints"
        case .benchmark:
            return "Fitness test"
        }
    }

    /// Why this session is in the plan, in one sentence.
    static func purpose(of archetype: Archetype) -> LocalizedStringResource {
        switch archetype {
        case .easyAerobic: "Builds your aerobic base. Keep it easy enough to talk in full sentences."
        case .tempo: "Raises the effort you can hold for a long time."
        case .norwegian4x4: "Four-minute efforts near your ceiling, a well-studied way to raise VO2 max."
        case .longIntervals: "Long efforts near your ceiling push your VO2 max up."
        case .shortIntervals: "Short, sharp reps rack up time close to your maximum."
        case .ronnestad30_15: "Dense short reps keep you close to your maximum for longer."
        case .hills: "Uphill efforts build power with less pounding."
        case .sprintIntervals: "All-out bursts for top-end power."
        case .benchmark: "Measures your fitness so your plan stays accurate."
        }
    }

    /// The hardest effort the session asks for, such as "Hard · RPE 7–8".
    static func peak(of structure: SessionStructure) -> EffortLevel { structure.peakEffort }

    /// A spoken summary of a session's structure for VoiceOver.
    static func spokenStructure(_ structure: SessionStructure) -> LocalizedStringResource {
        let work = structure.steps.filter { $0.role == .work }
        let minutes = structure.totalMinutes
        guard let first = work.first, work.count > 1 else {
            return "\(minutes) minutes at \(structure.peakEffort.name) effort"
        }
        return "\(minutes) minutes: warm-up, \(work.count) efforts of \(spokenDuration(first.seconds)) at \(first.effort.name) effort, then cool-down"
    }

    static func spokenDuration(_ seconds: Int) -> LocalizedStringResource {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60) minutes" : "\(seconds) seconds"
    }

    /// A step's duration for display: "4 min", "30 s", or "1 min 30 s".
    static func duration(_ seconds: Int) -> String {
        let components = Duration.seconds(seconds)
        return components.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
    }
}
