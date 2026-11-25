import Foundation
import TrainingKit

/// Guided audio: what Kesta says through a session, written by code from the plan and the
/// athlete's history, so it's free, instant, offline and always true. Every number comes from
/// the session; no line raises the planned effort.
///
/// Lines are whole, calm sentences that carry the athlete from one moment to the next, so the
/// session sounds like one coach talking rather than a list of announcements.
enum SessionScript {
    /// Where this session sits in the athlete's training.
    struct Context: Equatable {
        /// 1-based, among the block's sessions.
        var number: Int
        var total: Int
        /// Days since the athlete's last session, if there was one.
        var daysSinceLast: Int?
        /// A fitness test.
        var isTest: Bool

        static let none = Context(number: 0, total: 0, daysSinceLast: nil, isTest: false)
    }

    /// The opening: who this session is for today, then the shape of it.
    static func opening(_ context: Context, steps: [SessionStep], structure: SessionStructure) -> String {
        var parts: [String] = []
        if context.isTest && context.number == context.total && context.total > 1 {
            parts.append(String(localized: "Last session of the block: a fitness test, to see how far you've come."))
        } else if context.isTest {
            parts.append(String(localized: "Today is a fitness test. It sets where your plan starts from."))
        } else if context.number == 1 {
            parts.append(String(localized: "First session of your plan. We'll take it one step at a time."))
        } else if let days = context.daysSinceLast, days >= 10 {
            parts.append(String(localized: "Welcome back. It's been \(days) days, so keep today's efforts controlled."))
        } else if context.number > 1, context.number <= 3 {
            parts.append(String(localized: "Session \(context.number) of your plan."))
        }
        parts.append(overview(steps: steps, structure: structure))
        return parts.joined(separator: " ")
    }

    /// "Thirty-one minutes today: three reps of four minutes, hard, with three minutes easy
    /// between."
    static func overview(steps: [SessionStep], structure: SessionStructure) -> String {
        let work = steps.filter { $0.role == .work }
        let minutes = structure.totalMinutes
        if let test = work.first, test.endsByAthlete {
            return String(localized: "About \(minutes) minutes: a warm-up, the test, then a cool-down.")
        }
        guard let first = work.first, work.count > 1 else {
            let effort = String(localized: structure.peakEffort.name).lowercased()
            return String(localized: "\(minutes) minutes today, all at \(effort) effort.")
        }
        let effort = String(localized: first.effort.name).lowercased()
        let length = SessionCues.spokenLength(first.seconds).lowercased()
        if let rest = steps.first(where: { $0.role == .recovery }) {
            let restEffort = String(localized: rest.effort.name).lowercased()
            return String(localized: "\(minutes) minutes today: \(work.count) reps of \(length), \(effort), with \(SessionCues.spokenLength(rest.seconds).lowercased()) \(restEffort) between.")
        }
        return String(localized: "\(minutes) minutes today: \(work.count) reps of \(length), \(effort).")
    }

    /// When step `index` starts.
    static func stepStarts(at index: Int, in steps: [SessionStep]) -> String? {
        guard let step = steps[safe: index] else { return nil }
        let effort = String(localized: step.effort.name).lowercased()
        let length = SessionCues.spokenLength(step.seconds).lowercased()
        let Length = SessionCues.spokenLength(step.seconds)
        let talk = String(localized: step.effort.talkTest)
        let work = steps.indices.filter { steps[$0].role == .work }
        if step.endsByAthlete {
            return String(localized: "The test starts now. Find an even pace you can just hold, and tap Done when you finish.")
        }
        switch step.role {
        case .warmUp where step.effort > .easy:
            return String(localized: "Pick up to \(effort) for \(length), then settle.")
        case .warmUp:
            return String(localized: "Warm up easy for \(length). \(talk), and loosen up.")
        case .work where step.seconds < SessionCues.shortStep:
            if work.last == index { return String(localized: "Last one. Go.") }
            let previous = steps[safe: index - 1]
            if previous?.role != .recovery || (previous?.seconds ?? 0) >= SessionCues.shortStep {
                return String(localized: "\(work.count) reps of \(length), \(effort), with short rests. Go.")
            }
            return String(localized: "Go.")
        case .recovery where step.seconds < SessionCues.shortStep:
            return String(localized: "Ease off.")
        case .work:
            guard let position = work.firstIndex(of: index), work.count > 1 else {
                return String(localized: "\(Length), \(effort). \(talk).")
            }
            if position == work.count - 1 {
                return String(localized: "Last rep. \(Length), \(effort). Stay smooth to the end.")
            }
            if position == 0 {
                return String(localized: "Rep one of \(work.count). \(Length), \(effort). \(talk), no more.")
            }
            return String(localized: "Rep \(position + 1) of \(work.count). \(Length), \(effort).")
        case .recovery:
            let left = work.filter { $0 > index }.count
            let after = left == 1 ? String(localized: "One rep to go.") : String(localized: "\(left) reps to go.")
            return String(localized: "Recover. \(Length), \(effort). Let your breathing settle. \(after)")
        case .coolDown:
            return work.isEmpty
                ? String(localized: "Cool down for \(length), \(effort).")
                : String(localized: "That's the work done. Cool down for \(length), \(effort), and let your heart rate come down.")
        }
    }

    /// Ten seconds before a long rep, so the athlete is ready for the count.
    static func repComing(_ step: SessionStep, rep: (number: Int, total: Int)?) -> String {
        if let rep, rep.number == rep.total, rep.total > 1 { return String(localized: "Last rep in ten seconds.") }
        if let rep { return String(localized: "Rep \(rep.number) in ten seconds.") }
        return String(localized: "Ten seconds to go.")
    }

    static let halfway = String(localized: "Halfway. Hold this effort.")
    static let oneMinuteLeft = String(localized: "One minute left. Stay smooth.")

    static func finished(completed: Int, planned: Int) -> String {
        guard planned > 1 else { return String(localized: "That's the session done. Well done for showing up.") }
        return completed >= planned
            ? String(localized: "That's the session done: all \(planned) reps. Well done.")
            : String(localized: "That's the session done: \(completed) of \(planned) reps. That still counts.")
    }

    // MARK: - Heart rate

    enum Nudge: Equatable {
        case aboveZone
        case aboveEasy
        case belowZone

        var line: String {
            switch self {
            case .aboveZone: String(localized: "Heart rate's above the zone. Ease off a little.")
            case .aboveEasy: String(localized: "Heart rate's high for easy. Slow down a touch.")
            case .belowZone: String(localized: "Heart rate's below the zone. You can press a little, up to the planned effort.")
            }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
