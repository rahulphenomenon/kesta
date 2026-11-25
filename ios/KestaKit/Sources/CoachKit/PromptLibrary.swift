import Foundation
import TrainingKit

/// A versioned prompt for one task. Prompts live in code and are reviewed like code
/// (docs/ARCHITECTURE.md §4.2).
struct CoachPrompt: Sendable {
    let task: CoachTask
    let version: Int
    let instructions: String
    let text: String
    /// The response cap passed to the model, also used as headroom when checking that the prompt
    /// fits the on-device context.
    let maximumResponseTokens: Int
    /// Greedy sampling for repeatable answers on device. Gemini 3.6 and later ignore sampling.
    var greedy = false
    /// How much Gemini reasons before answering. `nil` keeps the model's default. Never sent to
    /// the on-device model.
    var cloudReasoning: CloudReasoning? = nil
    /// Worked examples added to the instructions for Gemini only. Google recommends examples in
    /// the exact output format; Apple's on-device model tends to copy them, so it gets none.
    var cloudExamples: String? = nil
    /// Small prompts that always fit the on-device context skip the token count, which costs
    /// time a live session doesn't have.
    var fitsOnDevice = false
}

/// Gemini's thinking level for a prompt (docs/ARCHITECTURE.md §4.4).
enum CloudReasoning: Sendable {
    /// For routine choices and short copy: fastest.
    case light
    case moderate
}

enum PromptLibrary {
    /// The fixed coach role shared by every task. It includes the copy rules from PRODUCT.md §8.
    static let coachRole = """
        You are Kesta, a cardio fitness coach. You are calm, precise and warm. \
        Safety comes first. Never invent measurements, numbers or medical claims. \
        Write short sentences in plain English. No hype, no guilt, no exclamation marks.
        """

    static let connectionCheck = CoachPrompt(
        task: .connectionCheck,
        version: 1,
        instructions: coachRole,
        text: """
            Write one sentence, at most 12 words, that greets an athlete who just opened the app \
            before training. Do not use numbers.
            """,
        maximumResponseTokens: 60
    )

    // MARK: - Block outline

    /// Version 1. The rules have already fixed the block; the model chooses inside it.
    static func outlineBlock(_ frame: PlanFrame) -> CoachPrompt {
        CoachPrompt(
            task: .outlineBlock,
            version: 8,
            instructions: coachRole + "\n\n" + """
                You choose the shape of a cardio training block. Kesta's rules already fixed the \
                weeks, days and safety limits, and they check every choice you make.
                - Use only the hard-session types listed as allowed for each phase.
                - When a week has two hard sessions, give them different types where allowed.
                - Match the goal. For an event, make the peak the sharpest allowed work. After a \
                break, prefer fourByFour and hold or gradual easy growth. To get fitter, build steadily.
                - Easy growth: hold keeps easy sessions the same, gradual adds a little each week, \
                steady adds the most the rules allow.
                - Fit: exactly one sentence of at most twenty words, to the athlete, using "you", on \
                why this plan suits them. Name one concrete fact from what you were told: their \
                goal, their event, how many days they train, their longest session, or how they \
                train. Never guess at anything else. This is cardio training: talk about fitness, \
                endurance or speed, never strength. DO NOT use digits. DO NOT name session types. \
                Avoid filler words such as safely, steadily, journey and unlock.
                """,
            text: outlineText(frame),
            maximumResponseTokens: 300,
            greedy: true,
            // Choosing from a few options and writing one sentence needs little reasoning, and
            // the user is waiting. Light is Gemini's lowest level (low).
            cloudReasoning: .light,
            cloudExamples: """
                Examples of the fit sentence, for other athletes:
                - Training for a half marathon in eight weeks, three days a week. Fit: Three days \
                a week is enough to build your endurance and sharpen your speed before race day.
                - Getting fitter on an indoor bike, forty-five minutes a session. Fit: Every \
                session fits your forty-five minutes on the bike, so you can keep it up week after week.
                """
        )
    }

    private static func outlineText(_ frame: PlanFrame) -> String {
        var lines: [String] = ["Athlete:"]
        lines.append("- Goal: " + goalText(frame))
        lines.append("- Level: \(frame.level)")
        lines.append("- \(frame.sessionsPerWeek) sessions a week, \(frame.hardSessionsPerWeek) of them hard; longest session \(frame.maxSessionMinutes) min; \(modeText(frame.mode))")
        if frame.isIntensityCapped { lines.append("- A health answer limits intensity, so there are no hard sessions.") }
        else if frame.hardSessionsPerWeek == 0 { lines.append("- Sessions are too short for intervals, so there are no hard sessions.") }

        lines.append("")
        lines.append("Block: \(frame.weeks.count) weeks.")
        for phase in [Phase.base, .build, .peak] {
            let weeks = frame.weeks.filter { $0.phase == phase }.map { $0.index + 1 }
            guard let first = weeks.first, let last = weeks.last else { continue }
            lines.append("- \(phase.rawValue): weeks \(first)–\(last)")
        }
        let lighter = frame.weeks.filter(\.isLighter).map { String($0.index + 1) }
        if !lighter.isEmpty { lines.append("- Lighter weeks: " + lighter.joined(separator: ", ")) }

        if frame.hardSessionsPerWeek > 0 {
            lines.append("")
            lines.append("Hard-session types:")
            for type in HardTypeOutput.allCases where frame.options.values.contains(where: { $0.contains(type.archetype) }) {
                lines.append("- \(type.rawValue): \(type.summary)")
            }
            lines.append("Allowed per phase (in build and peak you may also keep the slot's type from the phase before):")
            for phase in [Phase.base, .build, .peak] {
                let names = HardTypeOutput.allCases.filter { (frame.options[phase] ?? []).contains($0.archetype) }.map(\.rawValue)
                lines.append("- \(phase.rawValue): " + names.joined(separator: ", "))
            }
        }

        lines.append("")
        lines.append(frame.hardSessionsPerWeek > 0
            ? (frame.hardSessionsPerWeek == 1
                ? "Choose the types for the week's one hard session in the first entry, and the easy growth. Then write the fit."
                : "Choose the types for the week's two hard sessions, and the easy growth. Then write the fit.")
            : "There are no hard sessions, so the hard-session entries are ignored. Choose the easy growth, then write the fit.")
        return lines.joined(separator: "\n")
    }

    private static func goalText(_ frame: PlanFrame) -> String {
        switch frame.goal {
        case .getFitter: "get fitter"
        case .trainForEvent: frame.weeksToEvent.map { "train for an event in \($0) weeks" } ?? "train for an event"
        case .comeBack: "come back after a break"
        }
    }

    private static func modeText(_ mode: CardioMode) -> String {
        switch mode {
        case .outdoorRun: "runs outdoors"
        case .treadmill: "trains on a treadmill"
        case .outdoorRide: "rides outdoors"
        case .indoorBike: "rides an indoor bike"
        case .rower: "uses a rowing machine"
        case .skiErg: "uses a ski erg"
        case .elliptical: "uses an elliptical"
        case .airBike: "rides an air bike"
        case .walkHike: "walks briskly or hikes"
        case .swim: "swims"
        }
    }
}

extension HardTypeOutput {
    var archetype: Archetype {
        switch self {
        case .fourByFour: .norwegian4x4
        case .longIntervals: .longIntervals
        case .thirtyThirty: .shortIntervals
        case .thirtyFifteen: .ronnestad30_15
        }
    }

    /// What the model reads about each type.
    var summary: String {
        switch self {
        case .fourByFour: "4-minute hard efforts with 3 minutes easy between; the core VO2 max session"
        case .longIntervals: "3–5 minute hard efforts with short recoveries; builds time near your ceiling"
        case .thirtyThirty: "30 seconds very hard, 30 seconds easy, repeated; sharp work for build and peak"
        case .thirtyFifteen: "30 seconds very hard, 15 seconds easy, in sets; the hardest, for advanced athletes"
        }
    }
}

extension EasyGrowthOutput {
    var progression: EasyProgression {
        switch self {
        case .hold: .hold
        case .gradual: .gradual
        case .steady: .steady
        }
    }
}

