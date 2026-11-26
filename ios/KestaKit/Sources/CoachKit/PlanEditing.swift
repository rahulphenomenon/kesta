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

    public init(text: String, today: Date, machines: Set<CardioMode>, weekdays: Set<Int>, upcoming: [PlannedSession], calendar: Calendar = .current) {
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

@Generable(description: "Days the athlete can't train")
struct AwayOutput: Sendable {
    @Guide(description: "The days the athlete names, in order", .minimumCount(1), .maximumCount(7))
    var days: [WeekdayOutput]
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
        let format = DateFormatter()
        format.calendar = request.calendar
        format.timeZone = request.calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd (EEEE)"
        let days = (0..<14).compactMap { request.calendar.date(byAdding: .day, value: $0, to: request.today) }
        let calendarLines = days.map { day -> String in
            let session = request.upcoming.first { request.calendar.isDate($0.date, inSameDayAs: day) }
            return "\(format.string(from: day)): \(session.map { "\($0.archetype.promptName) on the \($0.mode.promptName)" } ?? "no session")"
        }
        return """
            Today: \(format.string(from: request.today))
            Machines now: \(request.machines.map(\.promptName).sorted().joined(separator: ", "))
            The next two weeks:
            \(calendarLines.joined(separator: "\n"))
            Request: \(request.text)
            """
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
                away: can't train for some days ("travelling Monday to Wednesday", "sick this week").
                trainingDays: which days of the week they can train ("only weekdays", "Mondays and Thursdays").
                daysPerWeek: how many days a week ("3 days a week").
                longDay: which day the long session is on ("long day Sunday").
                longestSession: how long a session can be ("only 40 minutes", "an hour max").
                unclear: anything else, such as harder or easier sessions, more intervals, or several changes at once.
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
        case .away: "List the days they name, in order. A whole week: monday and sunday."
        case .trainingDays: "List every day of the week they can train."
        case .daysPerWeek: "Give the number of days a week."
        case .longDay: "List the one day for the long session."
        case .longestSession: "Give the longest session in minutes. An hour is 60."
        case .unclear: ""
        }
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
            guard let first = output.days.first, let last = output.days.last else { return nil }
            let from = next(first, onOrAfter: request.calendar.startOfDay(for: request.today), request: request)
            return .skip(from: from, through: next(last, onOrAfter: from, request: request))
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
