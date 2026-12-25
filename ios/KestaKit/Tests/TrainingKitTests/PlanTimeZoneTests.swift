import Foundation
import Testing
@testable import TrainingKit

@Suite("A plan's days across time zones")
struct PlanTimeZoneTests {
    static func zone(_ identifier: String) throws -> TimeZone { try #require(TimeZone(identifier: identifier)) }

    static func calendar(_ identifier: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try zone(identifier)
        return calendar
    }

    static func midnight(_ year: Int, _ month: Int, _ day: Int, _ identifier: String) throws -> Date {
        let calendar = try calendar(identifier)
        let noon = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
        return calendar.startOfDay(for: noon)
    }

    /// A plan starting on 26 October 2026, across the end of summer time in both the US and Europe.
    static func block(in identifier: String) throws -> TrainingBlock {
        let start = try midnight(2026, 10, 26, identifier)
        let profile = MachinesAndTestsTests.profile(modes: [.outdoorRun, .indoorBike])
        return RuleBasedPlanner(calendar: try calendar(identifier)).makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start).block
    }

    static func days(_ block: TrainingBlock, in identifier: String) throws -> [DateComponents] {
        let calendar = try calendar(identifier)
        return ([block.startDate] + block.sessions.map(\.date)).map { calendar.dateComponents([.year, .month, .day], from: $0) }
    }

    @Test("Every session keeps its calendar day, at the start of the day", arguments: [
        ("America/New_York", "America/Los_Angeles"),
        ("America/Los_Angeles", "Asia/Tokyo"),
        ("Asia/Tokyo", "America/Los_Angeles"),
        ("Pacific/Kiritimati", "Pacific/Pago_Pago"),
        ("Europe/London", "Asia/Kolkata"),
    ])
    func keepsTheDay(from old: String, to new: String) throws {
        let block = try Self.block(in: old)
        let moved = block.reanchored(from: try Self.zone(old), to: try Self.zone(new))
        #expect(try Self.days(moved, in: new) == Self.days(block, in: old))
        let calendar = try Self.calendar(new)
        #expect(moved.sessions.allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
    }

    @Test("Without moving, New York's Tuesday is Los Angeles's Monday")
    func theBug() throws {
        let tuesday = try Self.midnight(2026, 10, 27, "America/New_York")
        #expect(try Self.calendar("America/Los_Angeles").component(.day, from: tuesday) == 26)
        #expect(tuesday.sameDay(from: try Self.zone("America/New_York"), in: try Self.zone("America/Los_Angeles")) == (try Self.midnight(2026, 10, 27, "America/Los_Angeles")))
    }

    @Test("There and back is the same plan, so two devices in different zones never disagree")
    func roundTrip() throws {
        let block = try Self.block(in: "America/New_York")
        let newYork = try Self.zone("America/New_York")
        let tokyo = try Self.zone("Asia/Tokyo")
        let away = block.reanchored(from: newYork, to: tokyo)
        #expect(away != block)
        #expect(away.revision == block.revision)
        #expect(away.startingFitness == block.startingFitness)
        #expect(away.reanchored(from: tokyo, to: newYork) == block)
        #expect(away.reanchored(from: tokyo, to: .gmt) == block.reanchored(from: newYork, to: .gmt))
    }

    @Test("The same zone changes nothing, across both clock changes")
    func sameZone() throws {
        for identifier in ["America/New_York", "Europe/Berlin", "Australia/Sydney"] {
            let block = try Self.block(in: identifier)
            let zone = try Self.zone(identifier)
            #expect(block.reanchored(from: zone, to: zone) == block)
            #expect(block.reanchored(from: nil, to: zone) == block)
        }
    }

    @Test("Days when the clocks change keep their day")
    func daylightSaving() throws {
        // 8 March 2026: New York springs forward; 1 November: it falls back.
        for (month, day) in [(3, 8), (3, 9), (11, 1), (11, 2)] {
            let there = try Self.midnight(2026, month, day, "America/New_York")
            let here = there.sameDay(from: try Self.zone("America/New_York"), in: try Self.zone("Europe/Paris"))
            #expect(here == (try Self.midnight(2026, month, day, "Europe/Paris")))
        }
    }

    @Test("A day whose midnight doesn't exist still starts on that day")
    func noMidnight() throws {
        // Havana's clocks go from midnight to one on 8 March 2026.
        let there = try Self.midnight(2026, 3, 8, "Europe/London")
        let here = there.sameDay(from: try Self.zone("Europe/London"), in: try Self.zone("America/Havana"))
        let calendar = try Self.calendar("America/Havana")
        #expect(calendar.dateComponents([.month, .day], from: here) == DateComponents(month: 3, day: 8))
        #expect(here.sameDay(from: try Self.zone("America/Havana"), in: try Self.zone("Europe/London")) == there)
    }

    @Test("With no zone kept, a plan goes to the nearest midnight")
    func unknownZone() throws {
        let block = try Self.block(in: "America/New_York")
        let guessed = block.reanchored(from: nil, to: try Self.zone("America/Los_Angeles"))
        #expect(guessed == block.reanchored(from: try Self.zone("America/New_York"), to: try Self.zone("America/Los_Angeles")))
    }

    @Test("The event stays on its day, whatever time of day it was picked at")
    func event() throws {
        var profile = MachinesAndTestsTests.profile(modes: [.outdoorRun])
        let newYork = try Self.zone("America/New_York"), tokyo = try Self.zone("Asia/Tokyo")
        profile.eventDate = try Self.midnight(2026, 11, 8, "America/New_York").addingTimeInterval(22 * 3600)
        #expect(profile.reanchored(from: newYork, to: tokyo).eventDate == (try Self.midnight(2026, 11, 8, "Asia/Tokyo")))
        #expect(profile.reanchored(from: nil, to: tokyo) == profile)
    }
}
