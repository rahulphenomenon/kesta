import Foundation
import FoundationModels
import Testing
import TrainingKit
@testable import CoachKit

/// A manual eval of "talk to the plan" against Apple's on-device model on this Mac. Free and
/// local. Runs only with `KESTA_LIVE_EVAL=1 swift test --filter PlanEditEval`.
@Suite("Plan edit eval (on-device, manual)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["KESTA_LIVE_EVAL"] == "1"))
struct PlanEditEvalTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Thursday 26 November 2026.
    static let today = Date(timeIntervalSince1970: 1_795_651_200)
    static func day(_ offset: Int) -> Date { today.addingTimeInterval(Double(offset) * 86_400) }

    static var request: PlanEditRequest {
        let upcoming = [
            PlannedSession(date: day(2), archetype: .longAerobic, mode: .outdoorRun, structure: SessionBuilder.longAerobic(minutes: 50)),
            PlannedSession(date: day(4), archetype: .norwegian4x4, mode: .rower, structure: SessionBuilder.norwegian4x4(reps: 3)),
            PlannedSession(date: day(5), archetype: .easyAerobic, mode: .outdoorRun, structure: SessionBuilder.easyAerobic(minutes: 35)),
            PlannedSession(date: day(6), archetype: .shortIntervals, mode: .indoorBike, structure: SessionBuilder.shortIntervals(reps: 10, sets: 1)),
            PlannedSession(date: day(9), archetype: .longAerobic, mode: .outdoorRun, structure: SessionBuilder.longAerobic(minutes: 55)),
        ]
        return PlanEditRequest(text: "", today: today, machines: [.outdoorRun, .rower, .indoorBike], weekdays: [2, 3, 4, 7], upcoming: upcoming, calendar: calendar)
    }

    /// Each request and the edit it should become (`nil` for requests Kesta shouldn't act on).
    static let cases: [(String, PlanEdit?)] = [
        ("I joined a pool, add swimming", .setMachines([.outdoorRun, .rower, .indoorBike, .swim])),
        ("I don't have access to a rower anymore", .setMachines([.outdoorRun, .indoorBike])),
        ("Do Monday's session on the bike instead", .swapMachine(session: day(4), to: .indoorBike)),
        ("Move Saturday's long run to Sunday", .move(session: day(2), to: day(3))),
        ("I'm travelling from Monday to Wednesday", .away(from: day(4), through: day(6), trainOn: [])),
        ("I'm on vacation next week and can only train on Wednesday", .away(from: day(4), through: day(10), trainOn: [day(6)])),
        ("I can only train 3 days a week now", .setDaysPerWeek(3)),
        ("Make my long day Sunday", .setLongDay(1)),
        ("I only have 40 minutes per session", .setLongestSession(minutes: 40)),
        ("Make the intervals harder", nil),
    ]

    @Test("Requests become the right edit", arguments: cases.indices)
    func interpret(_ index: Int) async throws {
        let (text, expected) = Self.cases[index]
        var request = Self.request
        request.text = text
        let model = SystemLanguageModel.default
        try #require(model.isAvailable, "On-device model unavailable")
        let clock = ContinuousClock()
        let start = clock.now
        func respond<Output: Generable>(_ prompt: CoachPrompt, _ type: Output.Type) async throws -> Output {
            let session = LanguageModelSession(model: model, instructions: Instructions(prompt.instructions))
            return try await session.respond(to: prompt.text, generating: type, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: prompt.maximumResponseTokens)).content
        }
        let kind = try await respond(PromptLibrary.interpretEditKind(request), PlanEditKindChoice.self).kind
        let details = PromptLibrary.interpretEditDetails(request, kind: kind)
        let output: (any Sendable)? = switch kind {
        case .unclear, .question: nil
        case .addMachines, .removeMachines: try await respond(details, MachinesOutput.self)
        case .swapMachine: try await respond(details, SwapOutput.self)
        case .moveSession: try await respond(details, MoveOutput.self)
        case .away: try await respond(details, AwayOutput.self)
        case .trainingDays, .longDay: try await respond(details, DaysOutput.self)
        case .daysPerWeek, .longestSession: try await respond(details, NumberOutput.self)
        }
        let edit = output.flatMap { PlanEditInterpreter.edit(kind: kind, details: $0, request: request) }
        print("── \(text) [\((clock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))]\n  \(kind) \(output.map { String(describing: $0) } ?? "")\n  → \(edit.map { String(describing: $0) } ?? "none")")
        #expect(edit == expected)
    }
}
