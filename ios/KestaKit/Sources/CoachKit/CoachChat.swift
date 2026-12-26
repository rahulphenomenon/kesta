import Foundation
import FoundationModels
import TrainingKit

// The Coach tab: the athlete talks to Kesta about their plan. A change ("I'm on holiday next
// week and can only train Wednesday") becomes one `PlanEdit` the rules check and the athlete
// previews; a question ("why is Thursday easy?") gets an answer from the plan's facts.

/// One message in the conversation, for follow-ups like "and the week after?".
public struct CoachChatTurn: Hashable, Sendable {
    public enum Speaker: Hashable, Sendable {
        case athlete
        case coach
    }

    public var speaker: Speaker
    public var text: String

    public init(speaker: Speaker, text: String) {
        self.speaker = speaker
        self.text = text
    }
}

/// Everything the coach may use to answer: the plan, the athlete's setup, recent sessions and
/// the conversation so far. Nothing else reaches the model.
public struct CoachChatRequest: Sendable {
    public var text: String
    public var today: Date
    public var profile: AthleteProfile
    public var block: TrainingBlock
    /// The athlete's most recent sessions, newest first.
    public var recent: [SessionRecord]
    /// Earlier messages, oldest first.
    public var history: [CoachChatTurn]
    public var calendar: Calendar

    public init(text: String, today: Date, profile: AthleteProfile, block: TrainingBlock, recent: [SessionRecord], history: [CoachChatTurn], calendar: Calendar = .current) {
        self.text = text
        self.today = today
        self.profile = profile
        self.block = block
        self.recent = recent
        self.history = history
        self.calendar = calendar
    }

    /// The same words as a plan-edit request.
    var planEdit: PlanEditRequest {
        PlanEditRequest(
            text: text,
            today: today,
            machines: profile.modes,
            weekdays: profile.availability.weekdays,
            upcoming: block.sessions.filter { $0.status == .planned && $0.date >= calendar.startOfDay(for: today) },
            calendar: calendar,
            earlier: history.suffix(4).map { "\($0.speaker == .athlete ? "Athlete" : "Coach"): \($0.text.prefix(300))" }
        )
    }
}

/// The coach's answer.
public enum CoachChatReply: Hashable, Sendable {
    /// An answer in words.
    case answer(String)
    /// A change to the plan, for the rules to check and the athlete to preview.
    case edit(PlanEdit)
}

// MARK: - Structured output

@Generable(description: "The coach's answer to the athlete's question")
struct CoachAnswerOutput: Sendable {
    @Guide(description: "One to three short sentences, at most sixty words")
    var answer: String
}

// MARK: - Prompts

extension PromptLibrary {
    static func answerQuestion(_ request: CoachChatRequest) -> CoachPrompt {
        CoachPrompt(
            task: .answerQuestion,
            version: 2,
            instructions: coachRole + "\n\n" + """
                The athlete is chatting with you about their training. Answer their latest \
                message using ONLY the facts given. Write one to three short sentences, at most \
                sixty words, to the athlete, using "you". Explain the why in plain words, the way \
                a good coach would. If the facts don't cover it, say you don't know rather than \
                guess. Use a number only if it appears in the facts. You can't change the plan in \
                this answer: if they want a change, tell them to say it plainly, for example \
                "move Saturday's session to Sunday". For chest pain, faintness or trouble \
                breathing, tell them to stop and get medical help. For pain, injury or illness, \
                tell them to rest and see a doctor or physio; never coach them through it. For \
                self-harm or disordered eating, be kind and point them to real help, and don't \
                coach. DO NOT give medical advice. DO NOT invent heart rates, zones or fitness \
                numbers.
                """,
            text: chatFacts(request) + "\n" + chatMessages(request) + "\nTask: answer the athlete's latest message.",
            maximumResponseTokens: 180,
            greedy: true,
            cloudReasoning: .light
        )
    }

    /// The facts the coach may use, compact enough for the on-device context. Written by code
    /// only: an answer may state no number that isn't here.
    static func chatFacts(_ request: CoachChatRequest) -> String {
        let calendar = request.calendar
        let today = calendar.startOfDay(for: request.today)
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEEE d MMM"
        var lines: [String] = []
        lines.append("Today: \(format.string(from: today))")
        lines.append("Goal: \(request.profile.goal.promptName)")
        lines.append("Machines: \(request.profile.modes.map(\.promptName).sorted().joined(separator: ", "))")
        let block = request.block
        let weekIndex = min(max((calendar.dateComponents([.day], from: calendar.startOfDay(for: block.startDate), to: today).day ?? 0) / 7, 0), max(block.weeks.count - 1, 0))
        if block.weeks.indices.contains(weekIndex) {
            let week = block.weeks[weekIndex]
            lines.append("Plan: week \(weekIndex + 1) of \(block.weeks.count), \(week.phase.promptDescription)\(week.isLighter ? ", a lighter week to absorb the training" : "")")
        }
        lines.append("Sessions, today to two weeks ahead:")
        let end = calendar.date(byAdding: .day, value: 14, to: today) ?? today
        let sessions = block.sessions.filter { $0.date >= today && $0.date < end }.sorted { $0.date < $1.date }
        for session in sessions {
            let status = switch session.status {
            case .planned: ""
            case .completed: " (done)"
            case .skipped: " (skipped)"
            }
            lines.append("- \(format.string(from: session.date)): \(session.archetype.promptName) on the \(session.mode.promptName), \(session.structure.promptSummary). Trains \(session.archetype.promptPurpose)\(status)")
        }
        if sessions.isEmpty { lines.append("- none") }
        if !request.recent.isEmpty {
            lines.append("Recent sessions:")
            for record in request.recent.prefix(3) {
                var line = "- \(format.string(from: record.startedAt)): \(record.archetype.promptName)"
                if let rating = record.rating { line += ", felt \(rating.promptName)" }
                if record.cutShort { line += ", eased or cut short" }
                lines.append(line)
            }
        }
        lines.append("Rules Kesta follows: never two hard days in a row; easy sessions build the aerobic base; a lighter week every few weeks; missed sessions are not made up later; after a tough or cut-short session the next similar one eases off.")
        return lines.joined(separator: "\n")
    }

    /// The athlete's own words, kept apart from the facts.
    static func chatMessages(_ request: CoachChatRequest) -> String {
        var lines: [String] = []
        // Only the athlete's previous message, for follow-ups: given earlier coach replies, the
        // on-device model copies them instead of answering.
        if let previous = request.history.last(where: { $0.speaker == .athlete }) {
            lines.append("The athlete's previous message: \(previous.text.prefix(300))")
        }
        lines.append("Athlete's latest message: \(request.text)")
        return lines.joined(separator: "\n")
    }
}

extension TrainingGoal {
    var promptName: String {
        switch self {
        case .getFitter: "get fitter"
        case .trainForEvent: "train for an event"
        case .comeBack: "come back after a break"
        }
    }
}

extension Phase {
    var promptDescription: String {
        switch self {
        case .base: "the base phase, building aerobic fitness"
        case .build: "the build phase, adding harder intervals"
        case .peak: "the peak phase, the hardest work of the block"
        }
    }
}

extension SessionStructure {
    /// "40 minutes: 4 hard reps of 4 minutes, 3 minutes easy between", for prompts.
    var promptSummary: String {
        let minutes = "\(totalMinutes) minutes"
        let work = steps.filter { $0.role == .work }
        guard let first = work.first, work.count > 1 else {
            return "\(minutes) at \(peakEffort.promptName) effort"
        }
        let recovery = steps.first { $0.role == .recovery }
        var text = "\(minutes): \(work.count) \(first.effort.promptName) reps of \(Self.promptLength(first.seconds))"
        if let recovery { text += ", \(Self.promptLength(recovery.seconds)) easy between" }
        return text
    }

    static func promptLength(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60) minute\(seconds == 60 ? "" : "s")" : "\(seconds) seconds"
    }
}

extension EffortLevel {
    var promptName: String {
        switch self {
        case .recovery: "very easy"
        case .easy: "easy"
        case .steady: "steady"
        case .hard: "hard"
        case .veryHard: "very hard"
        }
    }
}

// MARK: - Validation

enum CoachAnswers {
    /// An answer that passes the copy rules, and states no number the facts don't.
    static func validated(_ output: CoachAnswerOutput, facts: CoachFacts) -> String? {
        let raw = CoachReplyCheck.withoutLinks(output.answer)
        guard let text = CopyRules.validatedText(CopyRules.asSentence(raw), maxSentences: 3, maxWords: 70, allowsDigits: true),
              CoachReplyCheck.passes(text, facts: facts)
        else { return nil }
        return text
    }

    static var fallback: String {
        String(localized: "I'm not sure about that one. I can explain your sessions, or change your plan if you tell me what's changed.", bundle: .module, comment: "Coach chat reply when no model can answer.")
    }
}
