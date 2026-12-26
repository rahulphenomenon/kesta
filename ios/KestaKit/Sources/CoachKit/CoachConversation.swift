import Foundation
import FoundationModels
import TrainingKit

// The Coach tab is one long conversation with an agent that can see and change the athlete's
// training through a small set of tools, the way an assistant uses connectors. The same tools
// are the surface a connector for another assistant would expose later: reads are plain facts,
// and every change goes through the rules and waits for the athlete to confirm it.
//
// Context: the thread is endless, but the model sees only the recent turns. Everything that
// matters long term (profile, plan, history, fitness) lives in the app and is read fresh
// through the tools on every turn, so nothing goes stale and nothing needs remembering.

/// What the coach may read and propose. The app implements it over its stores.
public protocol CoachDataSource: Sendable {
    func profile() async -> AthleteProfile?
    func block() async -> TrainingBlock?
    /// Finished sessions, newest first.
    func recentSessions(limit: Int) async -> [SessionRecord]
    /// Fitness estimates, oldest first.
    func fitnessEstimates() async -> [FitnessEstimate]
    /// The plan after `edit`, under the rules, without applying it.
    func preview(_ edit: PlanEdit, today: Date) async -> Result<PlanEditResult, PlanEditRefusal>
}

/// One message to the coach, with the conversation so far.
public struct CoachConversationRequest: Sendable {
    /// The longest message the coach reads, in characters. Anything past it is dropped, so one
    /// message can't run up the cost of a turn.
    public static let maximumTextLength = 1_000

    public private(set) var text: String
    /// The whole thread, oldest first. The coach decides how much of it the model sees.
    public var history: [CoachChatTurn]
    public var today: Date
    public var calendar: Calendar
    public var data: any CoachDataSource

    public init(text: String, history: [CoachChatTurn], today: Date, calendar: Calendar = .current, data: any CoachDataSource) {
        self.text = String(text.prefix(Self.maximumTextLength))
        self.history = history
        self.today = today
        self.calendar = calendar
        self.data = data
    }
}

/// What the coach is doing, for a live status line while it works.
public enum CoachActivity: Hashable, Sendable {
    case readingProfile
    case readingPlan
    case readingHistory
    case readingProgress
    case checkingChange
    case writing
}

/// The coach's turn: what it says, and a change for the athlete to confirm, if it proposed one
/// the rules accept.
public struct CoachTurn: Hashable, Sendable {
    public var text: String
    public var edit: PlanEdit?
    /// Whether no model could answer, so asking again may help. False for answers code gave on
    /// purpose, such as the safety replies.
    public var isUnanswered: Bool

    public init(text: String, edit: PlanEdit? = nil, isUnanswered: Bool = false) {
        self.text = text
        self.edit = edit
        self.isUnanswered = isUnanswered
    }

    /// The turn when no model could answer.
    static var unanswered: CoachTurn { CoachTurn(text: CoachAnswers.fallback, isUnanswered: true) }
}

public typealias CoachActivityHandler = @Sendable (CoachActivity) -> Void

/// What the coach says about a change the rules accepted or refused, written by code from the
/// rules' own result, so it's always true.
public enum CoachEditSummary {
    public static func text(for result: PlanEditResult, edit: PlanEdit, calendar: Calendar = .current) -> String {
        var parts: [String] = []
        switch edit {
        case .away, .skip:
            let free: Set<Date> = if case .away(_, _, let days) = edit { days } else { [] }
            let eased = result.revision.changes.contains { $0.kind == .changed && $0.before?.archetype == $0.after?.archetype }
            if !free.isEmpty { parts.append(String(localized: "I've put your most important session on the day you're free.", bundle: .module, comment: "Coach chat: a key session moved to a free day.")) }
            parts.append(String(localized: "The sessions you can't do are skipped, not crammed in later.", bundle: .module, comment: "Coach chat: sessions skipped."))
            if eased { parts.append(String(localized: "Your first hard session back is a little lighter, so you ease back in.", bundle: .module, comment: "Coach chat: the first hard session after time away is lighter.")) }
        case .move:
            parts.append(String(localized: "Here's that session on its new day, still clear of your other hard days.", bundle: .module, comment: "Coach chat: a session moved."))
        case .swapMachine:
            parts.append(String(localized: "Same session, on the other machine.", bundle: .module, comment: "Coach chat: a session's machine changed."))
        case .setMachines, .setDays, .setDaysPerWeek, .setLongDay, .setLongestSession, .place:
            parts.append(String(localized: "I've rebuilt the rest of your plan around that, keeping your progress.", bundle: .module, comment: "Coach chat: the plan rebuilt for a new setup."))
        }
        parts.append(String(localized: "It's in your plan now. Undo if it's not right.", bundle: .module, comment: "Coach chat: a change was applied, with Undo."))
        return parts.joined(separator: " ")
    }

    public static func text(for refusal: PlanEditRefusal) -> String {
        switch refusal {
        case .noSessionThatDay: String(localized: "There's no session planned then, so there's nothing to change.", bundle: .module, comment: "Coach chat refusal.")
        case .inThePast: String(localized: "That day has passed. Changes apply from today.", bundle: .module, comment: "Coach chat refusal.")
        case .outsideTheBlock: String(localized: "That's outside your current block.", bundle: .module, comment: "Coach chat refusal.")
        case .dayTaken: String(localized: "There's already a session that day.", bundle: .module, comment: "Coach chat refusal.")
        case .hardDaysTooClose: String(localized: "That would put two hard days back to back, which the rules don't allow. Pick a day further from the other hard session.", bundle: .module, comment: "Coach chat refusal.")
        case .machineNotForIntervals: String(localized: "Hard intervals need a machine you can push on. Swimming and walking stay for easy sessions.", bundle: .module, comment: "Coach chat refusal.")
        case .machineNotForTest: String(localized: "The fitness test needs a machine its protocol allows.", bundle: .module, comment: "Coach chat refusal.")
        case .noMachines: String(localized: "You need at least one machine.", bundle: .module, comment: "Coach chat refusal.")
        case .noDays: String(localized: "You need at least one day open.", bundle: .module, comment: "Coach chat refusal.")
        case .tooShort(let minimum): String(localized: "Sessions need at least \(minimum) minutes.", bundle: .module, comment: "Coach chat refusal.")
        case .nothingToChange: String(localized: "Your plan already fits that.", bundle: .module, comment: "Coach chat refusal.")
        case .wouldReplaceTest: String(localized: "That day has a fitness test, so it stays.", bundle: .module, comment: "Coach chat refusal.")
        case .tooCloseToTest: String(localized: "Hard work right after a fitness test doesn't leave time to recover. Pick a day further from the test.", bundle: .module, comment: "Coach chat refusal.")
        }
    }
}
