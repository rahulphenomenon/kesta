import Foundation

/// Kesta's one intensity scale, used for every mode and every device (docs/TRAINING.md §1).
public enum EffortLevel: Int, CaseIterable, Comparable, Codable, Sendable {
    case recovery = 1
    case easy = 2
    case steady = 3
    case hard = 4
    case veryHard = 5

    /// Rating of perceived exertion on the CR-10 scale.
    public var rpe: ClosedRange<Int> {
        switch self {
        case .recovery: 1...2
        case .easy: 3...4
        case .steady: 5...6
        case .hard: 7...8
        case .veryHard: 9...10
        }
    }

    /// Target heart rate as a fraction of HRmax.
    public var heartRateFraction: ClosedRange<Double> {
        switch self {
        case .recovery: 0.50...0.60
        case .easy: 0.60...0.70
        case .steady: 0.70...0.80
        case .hard: 0.80...0.90
        case .veryHard: 0.90...1.00
        }
    }

    /// L4 and L5 count as hard minutes for the 80/20 split and progression limits.
    public var isHard: Bool { self >= .hard }

    public static func < (lhs: EffortLevel, rhs: EffortLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The heart-rate range for this level. Only call with a measured or labelled-estimate HRmax;
    /// the caller is responsible for showing that provenance.
    public func heartRateRange(hrMax: Int) -> ClosedRange<Int> {
        let low = Int((Double(hrMax) * heartRateFraction.lowerBound).rounded())
        let high = Int((Double(hrMax) * heartRateFraction.upperBound).rounded())
        return low...high
    }
}
