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
        if let test = session.benchmark { return test.title }
        if session.archetype == .custom {
            if let name = session.customName, !name.isEmpty { return "\(name)" }
            return builtName(for: session.structure)
        }
        guard let first = work.first else { return "Aerobic base" }
        switch session.archetype {
        case .easyAerobic:
            return "Aerobic base"
        case .longAerobic:
            return "Long aerobic"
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
        case .custom:
            return builtName(for: session.structure)
        }
    }

    /// A name for a built workout that has none: "5 × 3 min" or "Steady 40 min".
    static func builtName(for structure: SessionStructure) -> LocalizedStringResource {
        let work = structure.steps.filter { $0.role == .work }
        guard let first = work.first else { return "Your workout" }
        if work.count == 1 {
            return "\(first.effort.name) \(first.seconds / 60) min"
        }
        return "\(work.count) × \(duration(first.seconds))"
    }

    /// Why this session is in the plan, in one sentence.
    static func purpose(of archetype: Archetype) -> LocalizedStringResource {
        switch archetype {
        case .easyAerobic: "Builds your aerobic base. Keep it easy enough to talk in full sentences."
        case .longAerobic: "Your week's long session builds endurance. Easy enough to talk the whole way."
        case .tempo: "Raises the effort you can hold for a long time."
        case .norwegian4x4: "Four-minute efforts near your ceiling, a well-studied way to raise VO2 max."
        case .longIntervals: "Long efforts near your ceiling push your VO2 max up."
        case .shortIntervals: "Short reps keep you close to your maximum."
        case .ronnestad30_15: "Dense short reps keep you close to your maximum for longer."
        case .hills: "Uphill efforts build power with less pounding."
        case .sprintIntervals: "All-out bursts for top-end power."
        case .benchmark: "Measures your cardio fitness, so you can see it change."
        case .custom: "A workout you built. It counts toward your week, and the plan around it stays as it is."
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

    /// A distance in the athlete's road units: "1.5 mi", "2.4 km".
    static func distance(_ meters: Int) -> String {
        Measurement(value: Double(meters), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }
}

extension BenchmarkTest {
    var title: LocalizedStringResource {
        switch self {
        case .cooper12Minute: "12-minute run test"
        case .oneAndHalfMile: "1.5-mile run test"
        case .rockportWalk: "1-mile walk test"
        case .cyclingRamp: "Ramp test"
        }
    }

    /// What to do, in one or two sentences.
    var instructions: LocalizedStringResource {
        switch self {
        case .cooper12Minute: "Cover as much distance as you can in 12 minutes, at an even pace you can just hold."
        case .oneAndHalfMile: "Run 1.5 miles as fast as you can at an even pace. Tap Done when you finish."
        case .rockportWalk: "Walk 1 mile as briskly as you can without running. Tap Done when you finish."
        case .cyclingRamp: "Add about 20 watts every minute until you can't hold your cadence. Tap Done when you stop, and note your last full minute's power."
        }
    }
}
