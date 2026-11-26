import Foundation
import Testing
@testable import TrainingKit

/// Forecasts come from code, from measured values only (docs/TRAINING.md §5).
@Suite("Forecasts")
struct ForecastTests {
    static let now = PlannerSafetyTests.start
    static let day: TimeInterval = 86_400

    static func point(_ value: Double, daysAgo: Double, source: VO2Source = .appleHealth) -> FitnessEstimate {
        FitnessEstimate(vo2Max: value, source: source, measuredAt: now.addingTimeInterval(-daysAgo * day))
    }

    @Test("A steady rise projects along its line, with a range around it")
    func linearTrend() throws {
        // +0.25 a week for six weeks.
        let points = (0...6).map { Self.point(40 + 0.25 * Double($0), daysAgo: Double(42 - 7 * $0)) }
        let projection = try #require(FitnessTrend.projection(of: points, to: Self.now.addingTimeInterval(28 * Self.day), now: Self.now))
        #expect(abs(projection.weeklyChange - 0.25) < 0.0001)
        #expect(abs(projection.value - 42.5) < 0.0001)
        #expect(!projection.limited && !projection.shortened)
        #expect(projection.low <= projection.value - FitnessTrend.minimumHalfRange + 0.0001)
        #expect(projection.high >= projection.value + FitnessTrend.minimumHalfRange - 0.0001)
        #expect(projection.pointsUsed == 7)
    }

    @Test("Too few values, too short a span, or only estimates give no projection")
    func needsEnough() {
        let target = Self.now.addingTimeInterval(28 * Self.day)
        #expect(FitnessTrend.projection(of: [Self.point(40, daysAgo: 30), Self.point(41, daysAgo: 0)], to: target, now: Self.now) == nil)
        #expect(FitnessTrend.projection(of: [Self.point(40, daysAgo: 10), Self.point(40.5, daysAgo: 5), Self.point(41, daysAgo: 0)], to: target, now: Self.now) == nil)
        let estimates = (0...4).map { Self.point(40 + Double($0), daysAgo: Double(40 - 10 * $0), source: .nonExercise) }
        #expect(FitnessTrend.projection(of: estimates, to: target, now: Self.now) == nil)
    }

    @Test("Values older than 12 weeks don't count")
    func window() {
        let old = (0...5).map { Self.point(30 + Double($0), daysAgo: 200 - 7 * Double($0)) }
        #expect(FitnessTrend.projection(of: old, to: Self.now.addingTimeInterval(28 * Self.day), now: Self.now) == nil)
    }

    @Test("A trend steeper than training can deliver is held to the limit, and says so")
    func rateLimit() throws {
        let points = [Self.point(38, daysAgo: 28), Self.point(42, daysAgo: 14), Self.point(46, daysAgo: 0)]
        let projection = try #require(FitnessTrend.projection(of: points, to: Self.now.addingTimeInterval(28 * Self.day), now: Self.now))
        #expect(projection.limited)
        #expect(abs(projection.weeklyChange - FitnessTrend.maximumWeeklyChange) < 0.0001)
        #expect(abs(projection.value - (46 + 4 * FitnessTrend.maximumWeeklyChange)) < 0.0001)
    }

    @Test("Projections stop 12 weeks past the latest value")
    func horizon() throws {
        let points = (0...4).map { Self.point(40 + 0.1 * Double($0), daysAgo: Double(28 - 7 * $0)) }
        let projection = try #require(FitnessTrend.projection(of: points, to: Self.now.addingTimeInterval(365 * Self.day), now: Self.now))
        #expect(projection.shortened)
        #expect(projection.date == Self.now.addingTimeInterval(84 * Self.day))
    }

    // MARK: Race predictions

    @Test("Riegel: a 25:00 5 km predicts about 52:08 for 10 km")
    func riegel() {
        let seconds = RacePrediction.riegel(seconds: 1_500, meters: 5_000, to: 10_000)
        // 1500 × 2^1.06 = 3127.6 s.
        #expect(abs(seconds - 3_127.6) < 0.5)
    }

    @Test("Predictions use the closest distance and stay within four times it")
    func closestBasis() throws {
        let efforts = [
            RacePrediction.Basis(meters: 1_000, seconds: 270, date: Self.now.addingTimeInterval(-10 * Self.day)),
            RacePrediction.Basis(meters: 5_000, seconds: 1_500, date: Self.now.addingTimeInterval(-20 * Self.day)),
        ]
        let tenK = try #require(RacePrediction.predict(10_000, from: efforts, now: Self.now))
        #expect(tenK.basis.meters == 5_000)
        // A half marathon is over four times 5 km: no prediction.
        #expect(RacePrediction.predict(21_097.5, from: efforts, now: Self.now) == nil)
        // The same distance isn't predicted from itself.
        #expect(RacePrediction.predict(5_000, from: [efforts[1]], now: Self.now) == nil)
    }

    @Test("Old or too-short efforts don't predict anything")
    func stale() {
        let old = RacePrediction.Basis(meters: 5_000, seconds: 1_500, date: Self.now.addingTimeInterval(-300 * Self.day))
        #expect(RacePrediction.predict(10_000, from: [old], now: Self.now) == nil)
        // A 1 km effort under 3.5 minutes is outside Riegel's range.
        let short = RacePrediction.Basis(meters: 1_000, seconds: 200, date: Self.now)
        #expect(RacePrediction.predict(2_000, from: [short], now: Self.now) == nil)
    }
}
