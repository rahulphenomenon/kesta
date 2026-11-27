import Foundation
import Testing
@testable import TrainingKit

/// The fastest stretch for a distance, worked out by hand for each track.
@Suite("Best efforts")
struct BestEffortsTests {
    private typealias Sample = BestEfforts.Sample

    /// A sample every `step` seconds at a steady `speed` m/s for `seconds`.
    private func steady(speed: Double, seconds: Int, step: Int = 10, from start: Sample = Sample(distance: 0, time: 0)) -> [Sample] {
        stride(from: step, through: seconds, by: step).map {
            Sample(distance: start.distance + speed * Double($0), time: start.time + Double($0))
        }
    }

    @Test("Constant pace: 1 km at 4 m/s takes 250 s")
    func constantPace() throws {
        let track = [Sample(distance: 0, time: 0)] + steady(speed: 4, seconds: 1_200)
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: track))
        #expect(abs(effort.seconds - 250) < 0.001)
        #expect(abs(effort.speed - 4) < 0.001)
    }

    @Test("Interpolates between samples: 1 km at 3 m/s with 7 s samples is 333.3 s")
    func interpolatesBoundaries() throws {
        let track = [Sample(distance: 0, time: 0)] + steady(speed: 3, seconds: 700, step: 7)
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: track))
        #expect(abs(effort.seconds - 1_000.0 / 3) < 0.001)
    }

    @Test("Finds a fast middle: 3 m/s, then 1 km at 5 m/s, then 3 m/s")
    func fastMiddle() throws {
        let warmUp = [Sample(distance: 0, time: 0)] + steady(speed: 3, seconds: 300)
        let fast = steady(speed: 5, seconds: 200, from: try #require(warmUp.last))
        let coolDown = steady(speed: 3, seconds: 300, from: try #require(fast.last))
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: warmUp + fast + coolDown))
        #expect(abs(effort.seconds - 200) < 0.001)
        #expect(abs(effort.start - 300) < 0.001)
        #expect(abs(effort.end - 500) < 0.001)
    }

    @Test("A fast stretch shorter than the distance is topped up from either side")
    func fastStretchWithSlowEdges() throws {
        // 600 m at 6 m/s (100 s) inside 2 m/s running: the best 1 km adds 400 m at 2 m/s (200 s).
        let before = [Sample(distance: 0, time: 0)] + steady(speed: 2, seconds: 500)
        let fast = steady(speed: 6, seconds: 100, from: try #require(before.last))
        let after = steady(speed: 2, seconds: 500, from: try #require(fast.last))
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: before + fast + after))
        #expect(abs(effort.seconds - 300) < 0.001)
    }

    @Test("Distance not reached: no best effort, and not a shorter one stretched")
    func distanceNotReached() {
        let track = [Sample(distance: 0, time: 0)] + steady(speed: 4, seconds: 1_000)
        #expect(BestEfforts.fastest(covering: 5_000, in: track) == nil)
        #expect(BestEfforts.fastest(covering: 4_000, in: track) != nil)
        #expect(BestEfforts.fastest(covering: 1_000, in: []) == nil)
        #expect(BestEfforts.fastest(covering: 1_000, in: [Sample(distance: 2_000, time: 10)]) == nil)
    }

    @Test("Unsorted and duplicate samples give the same answer")
    func unsortedAndDuplicates() throws {
        let track = [Sample(distance: 0, time: 0)] + steady(speed: 4, seconds: 600)
        let messy = (track + track.prefix(20) + [Sample(distance: 100, time: 30)]).shuffled()
        let clean = try #require(BestEfforts.fastest(covering: 1_000, in: track))
        let shuffled = try #require(BestEfforts.fastest(covering: 1_000, in: messy))
        #expect(abs(clean.seconds - shuffled.seconds) < 0.001)
    }

    @Test("A distance that drops back counts as standing still, never as speed")
    func distanceDropsBack() throws {
        let track = [
            Sample(distance: 0, time: 0),
            Sample(distance: 500, time: 100),
            Sample(distance: 400, time: 150),
            Sample(distance: 1_000, time: 300),
        ]
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: track))
        #expect(abs(effort.seconds - 300) < 0.001)
    }

    @Test("A pause with no movement isn't counted as fast: it adds its time")
    func pauseAddsTime() throws {
        let first = [Sample(distance: 0, time: 0)] + steady(speed: 4, seconds: 125, step: 5)
        let standing = Sample(distance: 500, time: 425)
        let second = steady(speed: 4, seconds: 125, step: 5, from: standing)
        let effort = try #require(BestEfforts.fastest(covering: 1_000, in: first + [standing] + second))
        #expect(abs(effort.seconds - 550) < 0.001)
    }

    @Test("Modes: running distances on foot, longer ones on the bike, none indoors")
    func distancesForModes() {
        #expect(BestEffortDistance.distances(for: .outdoorRun).first == .oneKilometre)
        #expect(BestEffortDistance.distances(for: .outdoorRide) == [.tenKilometres, .twentyKilometres, .fortyKilometres])
        #expect(BestEffortDistance.distances(for: .indoorBike).isEmpty)
    }
}
