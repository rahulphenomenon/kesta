import Foundation
import FoundationModels
import TrainingKit

/// What the coach needs to turn the athlete's words into one plan edit: today, the athlete's
/// machines and days, and the sessions coming up, so "Saturday" and "the bike" resolve.
public struct PlanEditRequest: Sendable {
    public var text: String
    public var today: Date
    public var machines: Set<CardioMode>
    public var weekdays: Set<Int>
    public var upcoming: [PlannedSession]
    public var calendar: Calendar
    /// Earlier messages in a conversation, as "Athlete: …" and "Coach: …" lines, for follow-ups.
    public var earlier: [String]

    public init(text: String, today: Date, machines: Set<CardioMode>, weekdays: Set<Int>, upcoming: [PlannedSession], calendar: Calendar = .current, earlier: [String] = []) {
        self.earlier = earlier
        self.text = text
        self.today = today
        self.machines = machines
        self.weekdays = weekdays
        self.upcoming = upcoming
        self.calendar = calendar
    }
}

// MARK: - Structured output

@Generable(description: "The kind of change")
enum PlanEditKindOutput: String, CaseIterable, Sendable {
    case addMachines
    case removeMachines
    case swapMachine
    case moveSession
    case away
    case trainingDays
    case daysPerWeek
    case longDay
    case longestSession
    case question
    case unclear
}

@Generable(description: "A machine or way of training")
enum MachineOutput: String, CaseIterable, Sendable {
    case outdoorRun, treadmill, outdoorRide, indoorBike, rower, skiErg, elliptical, airBike, walk, swim
}

@Generable(description: "A day of the week")
enum WeekdayOutput: String, CaseIterable, Sendable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday
}

@Generable(description: "Which kind of change the athlete asks for")
struct PlanEditKindChoice: Sendable {
    var kind: PlanEditKindOutput
}

@Generable(description: "Machines named in the request")
struct MachinesOutput: Sendable {
    @Guide(description: "Only the machines the athlete names", .maximumCount(3))
    var machines: [MachineOutput]
}

@Generable(description: "One session done on another machine")
struct SwapOutput: Sendable {
    @Guide(description: "The day of the session the athlete means")
    var day: WeekdayOutput
    @Guide(description: "The machine the athlete wants to use instead")
    var machine: MachineOutput
}

@Generable(description: "One session moved to another day")
struct MoveOutput: Sendable {
    @Guide(description: "The day the session is on now")
    var day: WeekdayOutput
    @Guide(description: "The day the athlete wants it on")
    var newDay: WeekdayOutput
}

@Generable(description: "Which week")
enum AwayWeekOutput: String, CaseIterable, Sendable {
    case thisWeek, nextWeek, weekAfter
}

@Generable(description: "A stretch of days the athlete is away")
struct AwayOutput: Sendable {
    @Guide(description: "The week the time away starts in")
    var week: AwayWeekOutput
    @Guide(description: "The first day away. A whole week: monday")
    var firstDay: WeekdayOutput
    @Guide(description: "The last day away. A whole week: sunday")
    var lastDay: WeekdayOutput
    @Guide(description: "Only the days they say they CAN still train while away. Empty if they name none.", .maximumCount(6))
    var canTrain: [WeekdayOutput]
}

@Generable(description: "Days of the week")
struct DaysOutput: Sendable {
    @Guide(description: "Only the days the athlete names", .maximumCount(7))
    var days: [WeekdayOutput]
}

@Generable(description: "A number from the request")
struct NumberOutput: Sendable {
    @Guide(description: "The number the athlete says", .range(1...180))
    var number: Int
}

extension PromptLibrary {
    static func planEditFacts(_ request: PlanEditRequest) -> String {
        var lines = ["Today: \(dayFormat(request).string(from: request.today))"]
        lines.append("Machines now: \(request.machines.map(\.promptName).sorted().joined(separator: ", "))")
        lines.append(calendarFacts(request))
        if !request.earlier.isEmpty {
            lines.append("Earlier in this conversation:")
            lines += request.earlier
        }
        lines.append("Request: \(request.text)")
        return lines.joined(separator: "\n")
    }

    static func dayFormat(_ request: PlanEditRequest) -> DateFormatter {
        let format = DateFormatter()
        format.calendar = request.calendar
        format.timeZone = request.calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd (EEEE)"
        return format
    }

    /// The days from today to the end of the week after next, grouped into Monday-to-Sunday weeks
    /// labelled "this week", "next week" and "the week after", each day with its session. Dates
    /// come from here, so "next week" and "Wednesday" resolve to real days.
    static func calendarFacts(_ request: PlanEditRequest) -> String {
        let calendar = request.calendar
        let format = dayFormat(request)
        let today = calendar.startOfDay(for: request.today)
        // Days until the end of this Monday-to-Sunday week (Sunday is weekday 1).
        let toSunday = (8 - calendar.component(.weekday, from: today)) % 7
        let labels = ["This week", "Next week", "The week after"]
        var lines: [String] = ["Calendar:"]
        var offset = 0
        for (week, label) in labels.enumerated() {
            let last = toSunday + 7 * week
            lines.append("\(label):")
            while offset <= last {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { break }
                let session = request.upcoming.first { calendar.isDate($0.date, inSameDayAs: day) }
                let what = session.map { "\($0.archetype.promptName) on the \($0.mode.promptName)" } ?? "no session"
                lines.append("- \(format.string(from: day))\(offset == 0 ? ", today" : ""): \(what)")
                offset += 1
            }
        }
        return lines.joined(separator: "\n")
    }

    static func interpretEditKind(_ request: PlanEditRequest) -> CoachPrompt {
        CoachPrompt(
            task: .interpretEdit,
            version: 2,
            instructions: """
                Classify an athlete's request about their training plan as exactly one kind:
                addMachines: starts training on a new machine ("add swimming", "I bought a bike").
                removeMachines: can no longer use a machine ("no rower anymore", "my gym closed the treadmills").
                swapMachine: one session on a different machine ("do Monday's session on the bike").
                moveSession: one session to another day ("move Saturday's run to Sunday").
                away: a trip, holiday or illness on particular dates, even with a free day in it ("travelling Monday to Wednesday", "sick this week", "on vacation next week but free Wednesday").
                trainingDays: which days of the week they can train ("only weekdays", "Mondays and Thursdays").
                daysPerWeek: how many days a week from now on ("I can only train 3 days a week").
                longDay: which day the long session is on ("long day Sunday").
                longestSession: how long a session can be ("I only have 40 minutes per session", "an hour max").
                question: a question about their plan, a session or their training that asks for no change ("why is Thursday easy?", "what is this week for?", "how should the intervals feel?").
                unclear: a change Kesta can't make, such as harder or easier sessions, more intervals, or several unrelated changes at once.
                """,
            text: planEditFacts(request),
            maximumResponseTokens: 20,
            greedy: true,
            fitsOnDevice: true
        )
    }

    static func interpretEditDetails(_ request: PlanEditRequest, kind: PlanEditKindOutput) -> CoachPrompt {
        let task: String = switch kind {
        case .addMachines: "List only the machines the athlete wants to add."
        case .removeMachines: "List only the machines the athlete can no longer use."
        case .swapMachine: "Give the day of the session they mean and the machine they want instead."
        case .moveSession: "Give the day the session is on now and the day they want it on."
        case .away: ""
        case .trainingDays: "List every day of the week they can train."
        case .daysPerWeek: "Give the number of days a week."
        case .longDay: "List the one day for the long session."
        case .longestSession: "Give the longest session in minutes. An hour is 60."
        case .question, .unclear: ""
        }
        if kind == .away { return awayDetails(request) }
        return CoachPrompt(
            task: .interpretEdit,
            version: 2,
            instructions: "You read one detail from an athlete's request about their training plan. " + task + " DO NOT add anything they didn't say.",
            // Only the request: the calendar invites copying today's day instead of reading the words.
            text: (kind == .swapMachine || kind == .removeMachines
                ? "The athlete's machines: \(request.machines.map(\.promptName).sorted().joined(separator: ", "))\n"
                : "") + "Request: \(request.text)",
            maximumResponseTokens: 60,
            greedy: true,
            fitsOnDevice: true
        )
    }
}

extension PromptLibrary {
    /// Away, read as a week and weekdays, which the on-device model gets right far more often
    /// than copying dates; code turns them into dates.
    static func awayDetails(_ request: PlanEditRequest) -> CoachPrompt {
        let format = DateFormatter()
        format.calendar = request.calendar
        format.timeZone = request.calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEEE d MMMM"
        return CoachPrompt(
            task: .interpretEdit,
            version: 4,
            instructions: """
                You read when an athlete will be away from training. Weeks run Monday to Sunday. \
                week: thisWeek, nextWeek or weekAfter. "Next week" is nextWeek. \
                firstDay and lastDay: the days away; a whole week is monday to sunday. \
                canTrain: only the days they say they can still train while away, else empty. \
                DO NOT add anything they didn't say.
                """,
            text: "Today is \(format.string(from: request.today)).\nRequest: \(request.text)",
            maximumResponseTokens: 80,
            greedy: true,
            fitsOnDevice: true
        )
    }
}

enum PlanEditInterpreter {
    /// The model's details as a `PlanEdit`, or `nil` when they're malformed. The rules still
    /// decide whether the edit is allowed (`RuleBasedPlanner.apply`).
    static func edit(kind: PlanEditKindOutput, details: any Sendable, request: PlanEditRequest) -> PlanEdit? {
        switch (kind, details) {
        case (.addMachines, let output as MachinesOutput):
            let added = Set(output.machines.map(\.mode))
            return added.isEmpty ? nil : .setMachines(request.machines.union(added))
        case (.removeMachines, let output as MachinesOutput):
            let removed = Set(output.machines.map(\.mode))
            let remaining = request.machines.subtracting(removed)
            return removed.isEmpty || remaining.isEmpty ? nil : .setMachines(remaining)
        case (.swapMachine, let output as SwapOutput):
            return session(on: output.day, request: request).map { .swapMachine(session: $0, to: output.machine.mode) }
        case (.moveSession, let output as MoveOutput):
            guard let from = session(on: output.day, request: request) else { return nil }
            return .move(session: from, to: nearest(output.newDay, to: from, request: request))
        case (.away, let output as AwayOutput):
            return away(output, request: request)
        case (.trainingDays, let output as DaysOutput):
            let days = Set(output.days.map(\.calendarWeekday))
            return days.isEmpty ? nil : .setDays(days)
        case (.daysPerWeek, let output as NumberOutput):
            return (1...7).contains(output.number) ? .setDaysPerWeek(output.number) : nil
        case (.longDay, let output as DaysOutput):
            return output.days.count == 1 ? .setLongDay(output.days.first?.calendarWeekday) : nil
        case (.longestSession, let output as NumberOutput):
            return (15...180).contains(output.number) ? .setLongestSession(minutes: output.number) : nil
        default:
            return nil
        }
    }

    /// The stretch away as dates. Days that have already gone this week mean next week.
    static func away(_ output: AwayOutput, request: PlanEditRequest) -> PlanEdit? {
        let calendar = request.calendar
        let today = calendar.startOfDay(for: request.today)
        // Monday of this week (weekday 2), whatever the calendar's first weekday.
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        guard let monday = calendar.date(byAdding: .day, value: -sinceMonday, to: today) else { return nil }
        func date(_ weekday: WeekdayOutput, week: Int) -> Date? {
            calendar.date(byAdding: .day, value: 7 * week + (weekday.calendarWeekday + 5) % 7, to: monday)
        }
        var week = switch output.week {
        case .thisWeek: 0
        case .nextWeek: 1
        case .weekAfter: 2
        }
        if week == 0, let last = date(output.lastDay, week: 0), last < today { week = 1 }
        guard var first = date(output.firstDay, week: week), var last = date(output.lastDay, week: week) else { return nil }
        if last < first { last = calendar.date(byAdding: .day, value: 7, to: last) ?? last }
        first = max(first, today)
        guard last >= first else { return nil }
        let free = Set(output.canTrain.compactMap { day in
            (0...13).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
                .first { $0 <= last && calendar.component(.weekday, from: $0) == day.calendarWeekday }
        })
        // Every day free isn't time away.
        let span = (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        guard free.count < span else { return nil }
        return .away(from: first, through: last, trainOn: free)
    }

    /// The next upcoming session on that weekday.
    static func session(on weekday: WeekdayOutput, request: PlanEditRequest) -> Date? {
        request.upcoming.map(\.date).sorted().first { request.calendar.component(.weekday, from: $0) == weekday.calendarWeekday }
            .map { request.calendar.startOfDay(for: $0) }
    }

    /// The first day with that weekday on or after `date`.
    static func next(_ weekday: WeekdayOutput, onOrAfter date: Date, request: PlanEditRequest) -> Date {
        let start = request.calendar.startOfDay(for: date)
        let ahead = (weekday.calendarWeekday - request.calendar.component(.weekday, from: start) + 7) % 7
        return request.calendar.date(byAdding: .day, value: ahead, to: start) ?? start
    }

    /// The day with that weekday closest to `date`, three days either side; later on a tie.
    static func nearest(_ weekday: WeekdayOutput, to date: Date, request: PlanEditRequest) -> Date {
        let after = next(weekday, onOrAfter: date, request: request)
        let gap = request.calendar.dateComponents([.day], from: date, to: after).day ?? 0
        return gap <= 3 ? after : request.calendar.date(byAdding: .day, value: -7, to: after) ?? after
    }

    static func day(_ text: String, request: PlanEditRequest) -> Date? {
        let format = DateFormatter()
        format.calendar = request.calendar
        format.timeZone = request.calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.date(from: String(text.prefix(10))).map { request.calendar.startOfDay(for: $0) }
    }
}

extension MachineOutput {
    var mode: CardioMode {
        switch self {
        case .outdoorRun: .outdoorRun
        case .treadmill: .treadmill
        case .outdoorRide: .outdoorRide
        case .indoorBike: .indoorBike
        case .rower: .rower
        case .skiErg: .skiErg
        case .elliptical: .elliptical
        case .airBike: .airBike
        case .walk: .walkHike
        case .swim: .swim
        }
    }
}

extension WeekdayOutput {
    var calendarWeekday: Int {
        switch self {
        case .sunday: 1
        case .monday: 2
        case .tuesday: 3
        case .wednesday: 4
        case .thursday: 5
        case .friday: 6
        case .saturday: 7
        }
    }
}
