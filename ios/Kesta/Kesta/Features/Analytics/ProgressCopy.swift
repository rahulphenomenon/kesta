import Foundation
import TrainingKit

/// The words and number formats the Progress tab uses.
enum ProgressCopy {
    /// "4:12", or "1:02:33" past an hour.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        return Duration.seconds(whole).formatted(.time(pattern: whole >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    /// "3h 12m", "45m".
    static func total(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    static func vo2(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    /// "+2.3", "−0.4", "0.0".
    static func change(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        let magnitude = abs(rounded).formatted(.number.precision(.fractionLength(1)))
        if rounded > 0 { return "+\(magnitude)" }
        if rounded < 0 { return "−\(magnitude)" }
        return magnitude
    }

    static let shortDate = Date.FormatStyle.dateTime.day().month(.abbreviated)

    /// The sentence that opens Progress.
    static func sentence(for headline: FitnessHeadline, finished: Int) -> LocalizedStringResource {
        switch headline {
        case .estimated:
            return finished == 0
                ? "Your first session starts this page."
                : "Your VO2 max is still an estimate. A fitness test measures it."
        case .measured(let latest):
            return "Your VO2 max measured \(vo2(latest.vo2Max)) on \(latest.measuredAt.formatted(shortDate))."
        case .changed(let first, let latest):
            // The difference between the two values as shown, so the figures add up.
            let difference = ((latest.vo2Max * 10).rounded() - (first.vo2Max * 10).rounded()) / 10
            let size = vo2(abs(difference)), day = first.measuredAt.formatted(shortDate)
            return difference > 0
                ? "Your VO2 max is up \(size) since \(day)."
                : "Your VO2 max is down \(size) since \(day)."
        case .steady(let first, _):
            return "Your VO2 max has held steady since \(first.measuredAt.formatted(shortDate))."
        }
    }
}

extension VO2Source {
    /// A few lowercase words for a point on the chart.
    var chartLabel: LocalizedStringResource {
        switch self {
        case .lab: "lab"
        case .benchmark(.cooper12Minute): "12-min test"
        case .benchmark(.oneAndHalfMile): "1.5-mile test"
        case .benchmark(.rockportWalk): "walk test"
        case .benchmark(.cyclingRamp): "ramp test"
        case .appleHealth: "apple health"
        case .heartRateRatio: "hr estimate"
        case .nonExercise: "estimate"
        }
    }

    /// Where a value came from, for a row.
    var rowLabel: LocalizedStringResource {
        switch self {
        case .lab: "Lab test"
        case .benchmark(let test): test.title
        case .appleHealth: "Apple Health"
        case .heartRateRatio: "Estimated from your heart rates"
        case .nonExercise: "Estimated from your answers"
        }
    }

    /// The sentence under the big number.
    var sentence: LocalizedStringResource {
        switch self {
        case .lab: "From your lab test"
        case .benchmark(let test): "From your \(String(localized: test.title).lowercased())"
        case .appleHealth: "From Apple Health"
        case .heartRateRatio: "Estimated from your heart rates"
        case .nonExercise: "Estimated from your onboarding answers"
        }
    }
}

extension BestEffortDistance {
    var name: LocalizedStringResource {
        switch self {
        case .oneKilometre: "1 km"
        case .oneMile: "1 mile"
        case .fiveKilometres: "5 km"
        case .tenKilometres: "10 km"
        case .halfMarathon: "Half marathon"
        case .twentyKilometres: "20 km"
        case .fortyKilometres: "40 km"
        }
    }

    /// What to do to set this best effort.
    func prompt(walks: Bool) -> LocalizedStringResource {
        switch (self, walks) {
        case (.halfMarathon, false): "Run a half marathon outdoors to set this."
        case (.halfMarathon, true): "Walk a half marathon outdoors to set this."
        case (_, false): "Run \(String(localized: name)) outdoors to set this."
        case (_, true): "Walk \(String(localized: name)) outdoors to set this."
        }
    }

    func ridePrompt() -> LocalizedStringResource {
        "Ride \(String(localized: name)) outdoors to set this."
    }
}
