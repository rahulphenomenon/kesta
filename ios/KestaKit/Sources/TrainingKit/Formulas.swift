import Foundation

/// Kesta's fitness formulas. Each is a published equation with its source; none is tuned by feel
/// (docs/TRAINING.md §5). All VO2 max values are in ml·kg⁻¹·min⁻¹.
public enum Formulas {
    /// Age-predicted maximum heart rate: 208 − 0.7 × age.
    /// Tanaka H, Monahan KD, Seals DR. J Am Coll Cardiol. 2001;37(1):153–156.
    public static func tanakaHRMax(age: Int) -> Int {
        Int((208 - 0.7 * Double(age)).rounded())
    }

    /// Cooper 12-minute run: (distance in metres − 504.9) / 44.73.
    /// Cooper KH. JAMA. 1968;203(3):201–204.
    public static func cooperVO2Max(distanceMeters: Double) -> Double {
        (distanceMeters - 504.9) / 44.73
    }

    /// 1.5-mile (2,414 m) run: 3.5 + 483 / time in minutes. Common field formula (ACSM).
    public static func oneAndHalfMileVO2Max(timeMinutes: Double) -> Double {
        3.5 + 483 / timeMinutes
    }

    /// Rockport one-mile walk test.
    /// Kline GM et al. Med Sci Sports Exerc. 1987;19(3):253–259.
    /// - Parameters:
    ///   - sex: 1 for male, 0 for female (the formula's coefficient).
    ///   - heartRateEnd: heart rate at the end of the walk, in beats per minute.
    public static func rockportVO2Max(weightKg: Double, age: Int, sex: FormulaSex, timeMinutes: Double, heartRateEnd: Int) -> Double {
        let weightLb = weightKg * 2.20462
        return 132.853
            - 0.0769 * weightLb
            - 0.3877 * Double(age)
            + 6.315 * sex.coefficient
            - 3.2649 * timeMinutes
            - 0.1565 * Double(heartRateEnd)
    }

    /// Cycling ramp test: the ACSM leg-cycling equation applied at maximal aerobic power,
    /// 10.8 × MAP (W) / body mass (kg) + 7. A labelled estimate.
    public static func rampTestVO2Max(maximalAerobicPowerWatts: Double, weightKg: Double) -> Double {
        10.8 * maximalAerobicPowerWatts / weightKg + 7
    }

    /// Heart-rate ratio method: 15.3 × HRmax / HRrest. Needs both values measured.
    /// Uth N, Sørensen H, Overgaard K, Pedersen PK. Eur J Appl Physiol. 2004;91(1):111–115.
    public static func heartRateRatioVO2Max(hrMax: Int, hrRest: Int) -> Double {
        15.3 * Double(hrMax) / Double(hrRest)
    }

    /// Non-exercise estimate (BMI model):
    /// 56.363 + 1.921 × PA-R − 0.381 × age − 0.754 × BMI + 10.987 × sex.
    /// Jackson AS et al. Med Sci Sports Exerc. 1990;22(6):863–870.
    public static func nonExerciseVO2Max(activityRating: Int, age: Int, bodyMassIndex: Double, sex: FormulaSex) -> Double {
        56.363
            + 1.921 * Double(activityRating)
            - 0.381 * Double(age)
            - 0.754 * bodyMassIndex
            + 10.987 * sex.coefficient
    }
}

/// Where a VO2 max value came from, highest authority first (docs/TRAINING.md §5).
public enum VO2Source: Hashable, Codable, Sendable {
    case lab
    case benchmark(BenchmarkTest)
    case appleHealth
    case heartRateRatio
    case nonExercise

    /// Lower is more authoritative.
    public var rank: Int {
        switch self {
        case .lab: 0
        case .benchmark: 1
        case .appleHealth: 2
        case .heartRateRatio: 3
        case .nonExercise: 4
        }
    }
}

/// The benchmark tests Kesta guides and scores.
public enum BenchmarkTest: String, Hashable, Codable, Sendable, CaseIterable {
    case cooper12Minute
    case oneAndHalfMile
    case rockportWalk
    case cyclingRamp
}

/// A VO2 max value with its source and date. The source and date are always shown with it.
public struct FitnessEstimate: Hashable, Codable, Sendable {
    /// VO2 max values (ml/kg/min) a person can have; firestore.rules accepts the same range.
    public static let validVO2Max: ClosedRange<Double> = 10...100

    public var vo2Max: Double
    public var source: VO2Source
    public var measuredAt: Date

    public init(vo2Max: Double, source: VO2Source, measuredAt: Date) {
        self.vo2Max = vo2Max
        self.source = source
        self.measuredAt = measuredAt
    }

    /// The non-exercise estimate from onboarding answers, used when nothing better exists.
    public static func nonExercise(for profile: AthleteProfile, on date: Date) -> FitnessEstimate {
        let value = Formulas.nonExerciseVO2Max(
            activityRating: profile.current.activityRating,
            age: profile.age(on: date),
            bodyMassIndex: profile.bodyMassIndex,
            sex: profile.sex
        )
        // The regression runs outside human values at extreme answers; the estimate stays
        // inside the range any measured adult falls in (and the account accepts).
        return FitnessEstimate(vo2Max: min(max(value, FitnessEstimate.validVO2Max.lowerBound), FitnessEstimate.validVO2Max.upperBound), source: .nonExercise, measuredAt: date)
    }
}
