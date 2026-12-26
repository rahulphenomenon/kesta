import Foundation

/// Arithmetic behind the paywall's prices. Everything rounds against Kesta, so the screen never
/// promises more than the store charges.
public enum PlanPricing {
    /// What a year works out to a month, rounded up to the cent.
    public static func monthlyEquivalent(ofAnnual annual: Decimal) -> Decimal {
        rounded(annual / 12, scale: 2, .up)
    }

    /// Whole percent saved by paying for a year against twelve single months, rounded down.
    /// `nil` when there's no saving worth naming.
    public static func annualSaving(annual: Decimal, monthly: Decimal) -> Int? {
        guard annual > 0, monthly > 0 else { return nil }
        let year = monthly * 12
        guard annual < year else { return nil }
        let percent = rounded((year - annual) / year * 100, scale: 0, .down)
        let whole = NSDecimalNumber(decimal: percent).intValue
        return whole >= 5 ? whole : nil
    }

    private static func rounded(_ value: Decimal, scale: Int, _ mode: NSDecimalNumber.RoundingMode) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, mode)
        return output
    }
}

/// How long a trial lasts, in words the paywall and the reminder share.
public struct TrialLength: Hashable, Sendable {
    public enum Unit: Hashable, Sendable { case day, week, month, year }
    public var value: Int
    public var unit: Unit

    public init(value: Int, unit: Unit) {
        self.value = value
        self.unit = unit
    }

    /// Days, for the units that have a fixed number of them.
    public var days: Int? {
        switch unit {
        case .day: value
        case .week: value * 7
        case .month, .year: nil
        }
    }

    /// The day the trial turns into a paid plan.
    public func end(from start: Date, calendar: Calendar) -> Date? {
        let component: Calendar.Component = switch unit {
        case .day, .week: .day
        case .month: .month
        case .year: .year
        }
        return calendar.date(byAdding: component, value: days ?? value, to: start)
    }
}
