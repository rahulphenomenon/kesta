import Foundation
import Testing
@testable import TrainingKit

/// Records are real workouts, never estimates.
@Suite("Personal records")
struct RecordsTests {
    static let start = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400

    static func activity(_ id: String, _ mode: CardioMode, minutes: Double, meters: Double?, daysAgo: Double = 0) -> Activity {
        Activity(id: id, mode: mode, start: start.addingTimeInterval(-daysAgo * day), seconds: minutes * 60, meters: meters, origin: .kesta)
    }

    @Test("Longest, farthest and fastest each come from a real workout on that machine")
    func perMachine() throws {
        let activities = [
            Self.activity("row-long", .rower, minutes: 60, meters: 12_000, daysAgo: 10),
            Self.activity("row-fast", .rower, minutes: 20, meters: 5_200, daysAgo: 5),
            Self.activity("row-short", .rower, minutes: 4, meters: 1_200, daysAgo: 1),
            Self.activity("bike", .indoorBike, minutes: 45, meters: nil),
        ]
        let records = PersonalRecords.records(for: activities)
        let rower = try #require(records.first { $0.mode == .rower })
        #expect(rower.longest?.id == "row-long")
        #expect(rower.farthest?.id == "row-long")
        // The 4-minute piece is faster but too short to count.
        #expect(rower.fastest?.id == "row-fast")
        #expect(rower.workouts == 3)
        #expect(rower.totalMeters == 18_400)

        let bike = try #require(records.first { $0.mode == .indoorBike })
        #expect(bike.longest?.id == "bike")
        #expect(bike.farthest == nil && bike.fastest == nil && bike.totalMeters == nil)
        // Most time first.
        #expect(records.first?.mode == .rower)
    }

    @Test("An unbelievable distance is never a record")
    func plausibility() throws {
        let glitch = Self.activity("glitch", .outdoorRun, minutes: 20, meters: 20_000)
        let real = Self.activity("real", .outdoorRun, minutes: 30, meters: 6_000)
        let run = try #require(PersonalRecords.records(for: [glitch, real]).first)
        #expect(run.fastest?.id == "real" && run.farthest?.id == "real")
        #expect(run.longest?.id == "real")
    }

    @Test("Ties go to the workout that got there first")
    func ties() throws {
        let first = Self.activity("first", .treadmill, minutes: 30, meters: 5_000, daysAgo: 9)
        let second = Self.activity("second", .treadmill, minutes: 30, meters: 5_000, daysAgo: 2)
        let records = try #require(PersonalRecords.records(for: [second, first]).first)
        #expect(records.longest?.id == "first" && records.farthest?.id == "first" && records.fastest?.id == "first")
    }

    @Test("Pace is shown the way each sport counts it")
    func paceStyles() {
        // 4 m/s.
        #expect(PaceStyle(.outdoorRun).value(forSpeed: 4) == 250)
        #expect(PaceStyle(.rower).value(forSpeed: 4) == 125)
        #expect(PaceStyle(.swim).value(forSpeed: 1) == 100)
        #expect(abs(PaceStyle(.outdoorRide).value(forSpeed: 10) - 36) < 0.0001)
    }

    @Test("Easy and hard minutes count what was done, by the effort each step asked for")
    func intensitySplit() {
        let steps = [
            StepResult(role: .warmUp, effort: .easy, plannedSeconds: 600, actualSeconds: 600, skipped: false),
            StepResult(role: .work, effort: .hard, plannedSeconds: 240, actualSeconds: 240, skipped: false),
            StepResult(role: .work, effort: .hard, plannedSeconds: 240, actualSeconds: 0, skipped: true),
            StepResult(role: .coolDown, effort: .recovery, plannedSeconds: 300, actualSeconds: 120, skipped: false),
        ]
        let record = SessionRecord(plannedSessionID: nil, archetype: .norwegian4x4, mode: .rower, startedAt: Self.start, endedAt: Self.start, planned: SessionStructure([]), steps: steps)
        let split = IntensitySplit.of(record)
        #expect(split.easySeconds == 720 && split.hardSeconds == 240)
        #expect(split.easyShare == 0.75)
    }

    @Test("A measured trend compares the last four weeks with the four before, only with enough readings")
    func measuredTrend() throws {
        let samples = (0..<56).map { MeasuredTrend.Sample(date: Self.start.addingTimeInterval(-Double($0) * Self.day), value: $0 < 28 ? 52 : 56) }
        let change = try #require(MeasuredTrend.change(in: samples, now: Self.start))
        #expect(change.difference == -4)
        #expect(MeasuredTrend.change(in: Array(samples.prefix(10)), now: Self.start) == nil)
        let weekly = MeasuredTrend.weekly(samples, weeks: 8, now: Self.start, calendar: PlannerSafetyTests.calendar)
        #expect(weekly.count == 8)
        #expect(weekly.last?.value == 52 && weekly.first?.value == 56)
    }
}
