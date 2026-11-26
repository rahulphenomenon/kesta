import Foundation

// Forecasts, worked out by code from what was measured (docs/TRAINING.md §5: no model ever
// invents a projection). Each one says what it's based on, and is shown as a projection, not a
// promise.

/// Where VO2 max is heading, from the trend of measured values.
public enum FitnessTrend {
    /// Only values from the last 12 weeks count, so an old test doesn't steer today's trend.
    public static let windowDays = 84
    /// A trend needs at least three measured values...
    public static let minimumPoints = 3
    /// ...spread over at least three weeks.
    public static let minimumSpanDays = 21
    /// Projections reach at most 12 weeks past the latest value.
    public static let maximumHorizonDays = 84
    /// The fastest change a projection may show, in ml/kg/min a week. Helgerud et al. (Med Sci
    /// Sports Exerc 2007;39(4):665–671) found 4 × 4 intervals three times a week raised VO2 max
    /// from 55.5 to 60.5 ml/kg/min in 8 weeks, about 0.6 a week: among the largest gains reported
    /// for trained adults. A steeper trend is noise between estimates, so the projection is held
    /// to this rate either way and says so.
    public static let maximumWeeklyChange = 0.6
    /// Kesta's choice: the range is never narrower than ±1 ml/kg/min, so a few values on a
    /// near-straight line don't read as certainty.
    public static let minimumHalfRange = 1.0
    /// The range covers 80% of likely values (z = 1.2816 for a two-sided 80% interval).
    static let zScore = 1.2816

    /// A projected VO2 max on a day.
    public struct Projection: Hashable, Sendable {
        public var date: Date
        public var value: Double
        /// An 80% prediction range.
        public var low: Double
        public var high: Double
        /// The trend, in ml/kg/min a week, after the rate limit.
        public var weeklyChange: Double
        public var pointsUsed: Int
        /// Whether the measured trend was steeper than `maximumWeeklyChange` and was held to it.
        public var limited: Bool
        /// Whether `date` was further out than the horizon and was brought in to it.
        public var shortened: Bool
    }

    /// Whether a value is a measurement a trend can use: lab and fitness tests, and Apple Health.
    /// Estimates from answers or resting heart rate don't move with training the same way.
    public static func isMeasured(_ estimate: FitnessEstimate) -> Bool {
        switch estimate.source {
        case .lab, .benchmark, .appleHealth: true
        case .heartRateRatio, .nonExercise: false
        }
    }

    /// The projected VO2 max on `date`, by least-squares trend through the measured values of
    /// the last 12 weeks. `nil` without enough values, or when `date` isn't after the latest.
    public static func projection(of estimates: [FitnessEstimate], to date: Date, now: Date = .now) -> Projection? {
        let windowStart = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let points = estimates
            .filter { isMeasured($0) && $0.measuredAt >= windowStart && $0.measuredAt <= now && $0.vo2Max.isFinite }
            .sorted { $0.measuredAt < $1.measuredAt }
        guard points.count >= minimumPoints, let first = points.first, let last = points.last else { return nil }
        let span = last.measuredAt.timeIntervalSince(first.measuredAt) / 86_400
        guard span >= Double(minimumSpanDays) else { return nil }

        let horizonEnd = last.measuredAt.addingTimeInterval(Double(maximumHorizonDays) * 86_400)
        let target = min(date, horizonEnd)
        guard target > last.measuredAt else { return nil }

        // Days since the first value, against VO2 max.
        let xs = points.map { $0.measuredAt.timeIntervalSince(first.measuredAt) / 86_400 }
        let ys = points.map(\.vo2Max)
        let n = Double(points.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        let sxx = xs.map { ($0 - meanX) * ($0 - meanX) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).map { ($0 - meanX) * ($1 - meanY) }.reduce(0, +)
        let slope = sxy / sxx
        let intercept = meanY - slope * meanX

        let limitPerDay = maximumWeeklyChange / 7
        let used = min(max(slope, -limitPerDay), limitPerDay)
        let lastX = xs[xs.count - 1]
        let targetX = target.timeIntervalSince(first.measuredAt) / 86_400
        // From the trend's value at the latest point, at the (possibly limited) rate.
        let value = intercept + slope * lastX + used * (targetX - lastX)

        let residuals = zip(xs, ys).map { $1 - (intercept + slope * $0) }
        let sse = residuals.map { $0 * $0 }.reduce(0, +)
        let standardError = points.count > 2 ? (sse / (n - 2)).squareRoot() : 0
        let spread = standardError * (1 + 1 / n + (targetX - meanX) * (targetX - meanX) / sxx).squareRoot()
        let half = max(zScore * spread, minimumHalfRange)

        return Projection(
            date: target,
            value: value,
            low: value - half,
            high: value + half,
            weeklyChange: used * 7,
            pointsUsed: points.count,
            limited: used != slope,
            shortened: target < date
        )
    }
}

/// Race times predicted from a measured effort.
public enum RacePrediction {
    /// Riegel's endurance exponent for running: T₂ = T₁ × (D₂ / D₁)^1.06.
    /// Riegel PS. Athletic records and human endurance. Am Sci. 1981;69(3):285–290.
    public static let riegelExponent = 1.06
    /// Riegel's fit holds for efforts of about 3.5 minutes to 4 hours.
    public static let validSeconds: ClosedRange<Double> = 210...14_400
    /// Kesta predicts at most 4 times (or down to a quarter of) the known distance; further out
    /// the fit is weaker.
    public static let maximumRatio = 4.0
    /// Only efforts from the last 6 months speak for current fitness.
    public static let maximumAgeDays = 183

    /// A measured effort to predict from.
    public struct Basis: Hashable, Sendable {
        public var meters: Double
        public var seconds: Double
        public var date: Date

        public init(meters: Double, seconds: Double, date: Date) {
            self.meters = meters
            self.seconds = seconds
            self.date = date
        }
    }

    public struct Prediction: Hashable, Sendable {
        public var meters: Double
        public var seconds: Double
        public var basis: Basis
    }

    /// Riegel's formula.
    public static func riegel(seconds: Double, meters: Double, to targetMeters: Double) -> Double {
        seconds * pow(targetMeters / meters, riegelExponent)
    }

    /// A predicted time for `targetMeters`, from the effort closest in distance (the most recent
    /// when two are as close). `nil` when no effort is recent, in range, or a different distance.
    public static func predict(_ targetMeters: Double, from efforts: [Basis], now: Date = .now) -> Prediction? {
        let oldest = now.addingTimeInterval(-Double(maximumAgeDays) * 86_400)
        let candidates = efforts.filter { effort in
            let ratio = targetMeters / effort.meters
            return effort.date >= oldest && effort.date <= now
                && effort.meters > 0 && effort.seconds > 0
                && abs(ratio - 1) > 0.01
                && ratio <= maximumRatio && ratio >= 1 / maximumRatio
                && validSeconds.contains(effort.seconds)
        }
        let best = candidates.min { a, b in
            let da = abs(log(targetMeters / a.meters)), db = abs(log(targetMeters / b.meters))
            return da == db ? a.date > b.date : da < db
        }
        guard let best else { return nil }
        let seconds = riegel(seconds: best.seconds, meters: best.meters, to: targetMeters)
        guard validSeconds.contains(seconds) else { return nil }
        return Prediction(meters: targetMeters, seconds: seconds, basis: best)
    }
}
