import Foundation
import Testing
@testable import TrainingKit

@Suite("This iPhone and the account")
struct AccountMergeTests {
    static func workout(_ name: String, id: UUID = UUID(), at seconds: TimeInterval = 0) -> CustomWorkout {
        CustomWorkout(id: id, name: name, mode: .rower, warmUpMinutes: 5, main: .continuous(minutes: 30, effort: .easy), coolDownMinutes: 5, updatedAt: Date(timeIntervalSince1970: 1_790_000_000 + seconds))
    }

    static func names(_ library: [CustomWorkout]) -> [String] { library.map(\.name).sorted() }

    @Test("A workout added on either side is kept, and the newer edit wins")
    func additions() {
        let shared = UUID()
        let local = [Self.workout("here"), Self.workout("old", id: shared)]
        let account = [Self.workout("there"), Self.workout("new", id: shared, at: 60)]
        let merged = AccountMerge.library(local: local, account: account, known: [shared], isComplete: true)
        #expect(Self.names(merged) == ["here", "new", "there"])
    }

    @Test("A workout deleted on either side stays deleted")
    func deletions() {
        let here = Self.workout("deleted there"), there = Self.workout("deleted here")
        #expect(AccountMerge.library(local: [here], account: [there], known: [here.id, there.id], isComplete: true).isEmpty)
    }

    @Test("Nothing goes because the offline cache lacks it")
    func incompleteList() {
        let workout = Self.workout("kept")
        #expect(AccountMerge.library(local: [workout], account: [], known: [workout.id], isComplete: false) == [workout])
    }

    @Test("Joining another account deletes nothing on either side")
    func anotherAccount() {
        let merged = AccountMerge.library(local: [Self.workout("mine")], account: [Self.workout("theirs")], known: [], isComplete: true)
        #expect(Self.names(merged) == ["mine", "theirs"])
    }

    @Test("A date that lost its nanoseconds in the account is the same date")
    func storedDates() {
        let exact = FitnessEstimate(vo2Max: 44, source: .appleHealth, measuredAt: Date(timeIntervalSinceReferenceDate: 812_001_600.123456789))
        var stored = exact
        stored.measuredAt = Date(timeIntervalSinceReferenceDate: 812_001_600.123456)
        #expect(exact != stored)
        #expect(AccountMerge.isSame(exact, stored))
        stored.vo2Max = 44.1
        #expect(!AccountMerge.isSame(exact, stored))
    }

    @Test("A session done elsewhere doesn't make a different plan; an edit does")
    func samePlan() throws {
        let block = try PlanTimeZoneTests.block(in: "Europe/London")
        let first = try #require(block.sessions.first?.id)
        let last = try #require(block.sessions.last?.id)
        #expect(AccountMerge.isSamePlan(block.completing([first]), block.completing([last])))
        #expect(block.completing([first]).completedIDs == [first])
        var edited = block
        edited.mutateSession(last) { $0.mode = .swim }
        #expect(!AccountMerge.isSamePlan(block, edited))
        var newer = block
        newer.revision += 1
        #expect(!AccountMerge.isSamePlan(block, newer))
    }
}
