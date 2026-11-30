import Foundation
import FoundationModels
import Synchronization
import TrainingKit

// The coach's tools: what Gemini may look up and propose in the Coach tab. Each is an Apple
// `Tool`, so the same definitions run on Gemini through Firebase AI Logic and on Apple's model.
// They are the in-app version of a connector: reads return plain facts written by code, and the
// one write only proposes; the rules check it and the athlete confirms it.

/// Collects what a turn's tools saw and proposed, for validating and returning the answer.
final class CoachTurnLedger: Sendable {
    private let state = Mutex<(facts: [String], edit: PlanEdit?)>(([], nil))

    func record(_ facts: String) { state.withLock { $0.facts.append(facts) } }
    func propose(_ edit: PlanEdit) { state.withLock { $0.edit = edit } }
    var facts: String { state.withLock { $0.facts.joined(separator: "\n") } }
    var edit: PlanEdit? { state.withLock { $0.edit } }
}

/// Dates as the tools and the model share them: "Wed 9 Dec (2026-12-09)".
struct CoachDates: Sendable {
    let calendar: Calendar
    let today: Date

    private func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    func label(_ date: Date) -> String {
        "\(formatter("EEE d MMM").string(from: date)) (\(formatter("yyyy-MM-dd").string(from: date)))"
    }

    func isoDay(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }

    func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return formatter("yyyy-MM-dd").date(from: String(trimmed.prefix(10))).map { calendar.startOfDay(for: $0) }
    }

    /// This week, next week and the week after, Monday to Sunday, so "next Wednesday" resolves.
    var weeks: String {
        let start = calendar.startOfDay(for: today)
        let toSunday = (8 - calendar.component(.weekday, from: start)) % 7
        let monday = calendar.date(byAdding: .day, value: toSunday - 6, to: start) ?? start
        let names = ["This week", "Next week", "The week after"]
        return names.enumerated().map { index, name in
            let first = calendar.date(byAdding: .day, value: 7 * index, to: monday) ?? monday
            let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }.map(label)
            return "\(name): \(days.joined(separator: ", "))"
        }.joined(separator: "\n")
    }
}

struct ProfileTool: Tool {
    let name = "get_profile"
    let description = "The athlete's goal, machines, training days, session length limit, long-session day and level."
    let data: any CoachDataSource
    let ledger: CoachTurnLedger
    let activity: CoachActivityHandler

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        activity(.readingProfile)
        guard let profile = await data.profile() else { return "No profile yet." }
        let block = await data.block()
        let symbols = Calendar.current.weekdaySymbols
        let days = profile.availability.weekdays.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { symbols[$0 - 1] }
        var lines = [
            "Goal: \(profile.goal.promptName)",
            "Machines: \(profile.modes.map(\.promptName).sorted().joined(separator: ", "))",
            "Days they can train: \(days.joined(separator: ", "))",
            "Longest session: \(profile.availability.maxSessionMinutes) minutes",
        ]
        if let count = profile.availability.sessionsPerWeek { lines.append("Sessions per week: \(count)") }
        if let event = profile.eventGoal, !event.isEmpty { lines.append("Training for: \(event)") }
        if let date = profile.eventDate { lines.append("Event date: \(date.formatted(.dateTime.day().month(.wide).year()))") }
        if let long = profile.availability.longDay { lines.append("Long-session day: \(symbols[long - 1])") }
        if let block { lines.append("Level: \(block.level.promptName)") }
        if profile.health.hasFlag, !profile.health.clearedByDoctor {
            lines.append("Health: intensity is capped at steady until a doctor clears them")
        }
        let text = lines.joined(separator: "\n")
        ledger.record(text)
        return text
    }
}

struct PlanTool: Tool {
    let name = "get_plan"
    let description = "The athlete's sessions between two dates, with what each one is for and its status. Call it before talking about specific days or sessions."
    let data: any CoachDataSource
    let dates: CoachDates
    let ledger: CoachTurnLedger
    let activity: CoachActivityHandler

    @Generable
    struct Arguments {
        @Guide(description: "First day, yyyy-MM-dd")
        var from: String
        @Guide(description: "Last day, yyyy-MM-dd. At most five weeks after the first.")
        var to: String
    }

    func call(arguments: Arguments) async throws -> String {
        activity(.readingPlan)
        guard let block = await data.block() else { return "No plan yet." }
        let calendar = dates.calendar
        let today = calendar.startOfDay(for: dates.today)
        let from = dates.parse(arguments.from) ?? today
        let to = min(dates.parse(arguments.to) ?? calendar.date(byAdding: .day, value: 13, to: from)!, calendar.date(byAdding: .day, value: 35, to: from)!)
        let sessions = block.sessions.filter { calendar.startOfDay(for: $0.date) >= from && calendar.startOfDay(for: $0.date) <= to }.sorted { $0.date < $1.date }
        var lines: [String] = []
        let blockStart = calendar.startOfDay(for: block.startDate)
        var lastWeek = -1
        for session in sessions {
            let week = (calendar.dateComponents([.day], from: blockStart, to: calendar.startOfDay(for: session.date)).day ?? 0) / 7
            if week != lastWeek, block.weeks.indices.contains(week) {
                let info = block.weeks[week]
                lines.append("Plan week \(week + 1) of \(block.weeks.count), \(info.phase.promptDescription)\(info.isLighter ? ", a lighter week" : ""):")
                lastWeek = week
            }
            let status = switch session.status {
            case .planned: calendar.startOfDay(for: session.date) < today ? " (missed)" : ""
            case .completed: " (done)"
            case .skipped: " (skipped)"
            }
            let kind = session.benchmark != nil ? "fitness test" : session.archetype.promptName
            lines.append("- \(dates.label(session.date)): \(kind) on the \(session.mode.promptName), \(session.structure.promptSummary); trains \(session.archetype.promptPurpose)\(session.isHard ? "; a hard day" : "")\(status)")
        }
        if lines.isEmpty { lines.append("No sessions between \(dates.label(from)) and \(dates.label(to)).") }
        if let end = block.endDate { lines.append("The block ends \(dates.label(end)).") }
        let text = lines.joined(separator: "\n")
        ledger.record(text)
        return text
    }
}

struct HistoryTool: Tool {
    let name = "get_recent_sessions"
    let description = "The athlete's most recent finished sessions: what they were, how they felt, and whether they were eased or cut short."
    let data: any CoachDataSource
    let dates: CoachDates
    let ledger: CoachTurnLedger
    let activity: CoachActivityHandler

    @Generable
    struct Arguments {
        @Guide(description: "How many sessions", .range(1...10))
        var count: Int
    }

    func call(arguments: Arguments) async throws -> String {
        activity(.readingHistory)
        let records = await data.recentSessions(limit: min(max(arguments.count, 1), 10))
        guard !records.isEmpty else { return "No finished sessions yet." }
        let lines = records.map { record -> String in
            var line = "- \(dates.label(record.startedAt)): \(record.archetype.promptName) on the \(record.mode.promptName), \(record.activeSeconds / 60) minutes"
            if record.plannedWorkReps > 1 { line += ", \(record.completedWorkReps) of \(record.plannedWorkReps) hard reps" }
            if let rating = record.rating { line += ", felt \(rating.promptName)" }
            if !record.adaptations.isEmpty { line += ", eased mid-session because \(record.adaptations.map(\.trigger.promptReason).joined(separator: "; "))" }
            if record.endedEarly { line += ", ended early" }
            return line
        }
        let text = lines.joined(separator: "\n")
        ledger.record(text)
        return text
    }
}

struct FitnessTool: Tool {
    let name = "get_fitness"
    let description = "The athlete's VO2 max estimates over time, each with how it was measured, and the block's target. Use these exact values; never estimate your own."
    let data: any CoachDataSource
    let dates: CoachDates
    let ledger: CoachTurnLedger
    let activity: CoachActivityHandler

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        activity(.readingProgress)
        let estimates = await data.fitnessEstimates()
        guard !estimates.isEmpty else { return "No fitness estimates yet. A fitness test in the plan will measure it." }
        var lines = estimates.suffix(8).map { estimate in
            "- \(dates.label(estimate.measuredAt)): VO2 max \(Int(estimate.vo2Max.rounded())) ml/kg/min, \(estimate.source.promptName)"
        }
        if let block = await data.block() {
            lines.append("Target by the end of the block: \(Int(block.targetVO2Max.rounded())) ml/kg/min")
        }
        lines.append("Estimates from answers or heart rate are rough; a fitness test or lab test is the real measure.")
        let text = lines.joined(separator: "\n")
        ledger.record(text)
        return text
    }
}

@Generable(description: "One change to the athlete's plan")
struct PlanChangeArguments: Sendable {
    @Guide(description: "The kind of change")
    var kind: PlanChangeKindOutput
    @Guide(description: "addMachines, removeMachines, swapMachine: the machines. Otherwise empty.", .maximumCount(3))
    var machines: [MachineOutput]
    @Guide(description: "swapMachine, moveSession: the day of the session, yyyy-MM-dd. away: the first day away. Otherwise empty.")
    var day: String
    @Guide(description: "moveSession: the new day, yyyy-MM-dd. away: the last day away. Otherwise empty.")
    var otherDay: String
    @Guide(description: "away: the days inside the stretch they can still train, yyyy-MM-dd. Otherwise empty.", .maximumCount(7))
    var canTrain: [String]
    @Guide(description: "trainingDays: every weekday they can train. longDay: the one day. Otherwise empty.", .maximumCount(7))
    var weekdays: [WeekdayOutput]
    @Guide(description: "daysPerWeek: the number of days. longestSession: minutes. Otherwise 0.")
    var number: Int
}

@Generable(description: "A kind of plan change")
enum PlanChangeKindOutput: String, CaseIterable, Sendable {
    case addMachines
    case removeMachines
    case swapMachine
    case moveSession
    case away
    case trainingDays
    case daysPerWeek
    case longDay
    case longestSession
}

struct ProposeChangeTool: Tool {
    let name = "propose_plan_change"
    let description = """
        Proposes one change to the plan. Kesta's training rules check it and work out exactly what \
        moves. If accepted, the athlete sees the changes as a card and applies them with one tap; \
        nothing changes until then. Kinds: addMachines, removeMachines, swapMachine (one session \
        on another machine), moveSession, away (a stretch away, with any days inside it they can \
        still train; the most valuable session of that week moves to a free day, the rest are \
        skipped, and the first hard session back is a little lighter), trainingDays, daysPerWeek, \
        longDay, longestSession.
        """
    let data: any CoachDataSource
    let dates: CoachDates
    let ledger: CoachTurnLedger
    let activity: CoachActivityHandler

    typealias Arguments = PlanChangeArguments

    func call(arguments: PlanChangeArguments) async throws -> String {
        activity(.checkingChange)
        guard let profile = await data.profile() else { return "There's no plan to change yet." }
        guard let edit = Self.edit(arguments, profile: profile, dates: dates) else {
            return "Not proposed: the details were incomplete. Check the dates against the calendar and try again, or ask the athlete."
        }
        switch await data.preview(edit, today: dates.today) {
        case .success(let result):
            ledger.propose(edit)
            let lines = result.revision.changes.map { change -> String in
                let day = dates.label(change.date)
                switch change.kind {
                case .removed:
                    return "- \(day): \(change.before.map(\.archetype.promptName) ?? "session") skipped"
                case .added:
                    return "- \(day): \(change.after.map(\.archetype.promptName) ?? "session") added"
                case .changed:
                    let before = change.before.map { "\($0.archetype.promptName), \($0.structure.promptSummary)" } ?? ""
                    let after = change.after.map { "\($0.archetype.promptName), \($0.structure.promptSummary)" } ?? ""
                    return "- \(day): \(before) becomes \(after)"
                }
            }
            let text = "Accepted by the rules. Waiting for the athlete to tap Apply. What would change:\n" + lines.joined(separator: "\n")
            ledger.record(text)
            return text
        case .failure(let refusal):
            return "Refused by the rules: \(CoachEditSummary.text(for: refusal)) Nothing was proposed."
        }
    }

    static func edit(_ arguments: PlanChangeArguments, profile: AthleteProfile, dates: CoachDates) -> PlanEdit? {
        let machines = Set(arguments.machines.map(\.mode))
        let day = dates.parse(arguments.day)
        let other = dates.parse(arguments.otherDay)
        switch arguments.kind {
        case .addMachines:
            return machines.isEmpty ? nil : .setMachines(profile.modes.union(machines))
        case .removeMachines:
            let remaining = profile.modes.subtracting(machines)
            return machines.isEmpty || remaining.isEmpty ? nil : .setMachines(remaining)
        case .swapMachine:
            guard let day, let mode = arguments.machines.first?.mode else { return nil }
            return .swapMachine(session: day, to: mode)
        case .moveSession:
            guard let day, let other else { return nil }
            return .move(session: day, to: other)
        case .away:
            guard var first = day, var last = other ?? day else { return nil }
            if last < first { swap(&first, &last) }
            let free = Set(arguments.canTrain.compactMap(dates.parse).filter { $0 >= first && $0 <= last })
            return .away(from: first, through: last, trainOn: free)
        case .trainingDays:
            let days = Set(arguments.weekdays.map(\.calendarWeekday))
            return days.isEmpty ? nil : .setDays(days)
        case .daysPerWeek:
            return (1...7).contains(arguments.number) ? .setDaysPerWeek(arguments.number) : nil
        case .longDay:
            return arguments.weekdays.count == 1 ? .setLongDay(arguments.weekdays.first?.calendarWeekday) : nil
        case .longestSession:
            return (15...180).contains(arguments.number) ? .setLongestSession(minutes: arguments.number) : nil
        }
    }
}

extension TrainingLevel {
    var promptName: String {
        switch self {
        case .beginner: "beginner"
        case .intermediate: "intermediate"
        case .advanced: "advanced"
        }
    }
}

extension VO2Source {
    var promptName: String {
        switch self {
        case .lab: "measured in a lab"
        case .benchmark: "measured by a fitness test"
        case .appleHealth: "from Apple Health"
        case .heartRateRatio: "a rough estimate from heart rate"
        case .nonExercise: "a rough estimate from onboarding answers"
        }
    }
}

// MARK: - The agent's instructions

extension PromptLibrary {
    static let coachAgentVersion = 1

    static func coachAgentInstructions(dates: CoachDates) -> String {
        """
        You are Coach Kai, Kesta's coach, talking with one athlete in an ongoing chat inside the Kesta app. \
        Kesta is a cardio interval-training coach whose goal is higher VO2 max and better \
        conditioning. You are calm, warm and precise, like a good coach texting their athlete.

        How you work:
        - Their profile and the next three weeks of their plan are in the message. Use your tools \
        for anything else (further ahead, past sessions, fitness); never guess facts about their \
        plan, history, fitness or profile.
        - To change the plan, call propose_plan_change with the one change that best does what \
        they asked, using dates from the calendar below. Kesta's rules check it. If it's accepted, \
        the athlete sees the changes as a card and taps Apply; it is NOT applied yet. Tell them in \
        a sentence or two what will change and why it's good training, then let them apply it. \
        If it's refused, explain why plainly and offer the closest alternative.
        - If what they want is unclear, ask one short question instead of guessing.
        - You can change: machines, training days, days per week, the long-session day, the \
        longest session, moving a session, doing a session on another machine, and time away \
        (including the days they can still train).
        - You can't: make sessions harder, add intervals, or change heart-rate zones, fitness \
        targets or safety limits. Kesta's rules set those. Say so kindly.
        - Use only numbers that appear in your tool results. Never estimate VO2 max, heart rates \
        or zones yourself.
        - No medical advice. For pain, injury or illness, suggest an easy day and checking with a \
        doctor or physio.

        Style: plain sentences, usually one to three, up to five when explaining. Use "you". No \
        markdown headings, no exclamation marks, no hype, no emoji.

        Calendar (weeks run Monday to Sunday; today is \(dates.label(dates.today))):
        \(dates.weeks)
        """
    }

    /// The recent conversation and the new message. Older turns stay in the app; the plan and
    /// profile are always read fresh through the tools, so they never need remembering.
    static func coachAgentPrompt(_ request: CoachConversationRequest, turns: Int = 12) -> String {
        var lines: [String] = []
        let recent = request.history.suffix(turns)
        if !recent.isEmpty {
            lines.append("The conversation so far:")
            for turn in recent {
                lines.append("\(turn.speaker == .athlete ? "Athlete" : "Coach"): \(String(turn.text.prefix(600)))")
            }
            lines.append("")
        }
        lines.append("Athlete: \(request.text)")
        return lines.joined(separator: "\n")
    }
}

enum CoachAgentReplies {
    /// The agent's reply, cleaned to the copy rules, or `nil` when it states a number no tool or
    /// calendar gave it, or talks off-topic.
    static func validated(_ raw: String, facts: String, hasEvent: Bool) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "!", with: ".")
            .replacingOccurrences(of: "**", with: "")
        while text.contains("..") { text = text.replacingOccurrences(of: "..", with: ".") }
        guard !text.isEmpty, text.count <= 1_200 else { return nil }
        guard !CopyRules.mentionsStrength(text), hasEvent || !CopyRules.mentionsEvent(text) else { return nil }
        guard numbers(in: text).isSubset(of: numbers(in: facts)) else { return nil }
        return text
    }

    /// Numbers without leading zeros, so "09" in a date matches "9" in a sentence.
    static func numbers(in text: String) -> Set<String> {
        Set(text.split { !$0.isNumber }.map { String(Int($0) ?? 0) })
    }
}
