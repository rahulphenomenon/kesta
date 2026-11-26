import SwiftUI
import TrainingKit

/// Speed and endurance on every machine: the longest, farthest and fastest workout, from Kesta
/// and, with permission, Apple Health. Each record is one real workout.
struct RecordsSection: View {
    let records: [MachineRecords]
    /// Finished sessions with a receipt, so a Kesta record opens it.
    let receipts: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            ForEach(records) { machine in
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    ProgressLabel(
                        title: "records · \(String(localized: machine.mode.name).lowercased())",
                        trailing: "\(machine.workouts) · \(ProgressCopy.total(Int(machine.totalSeconds)))"
                    )
                    VStack(spacing: 0) {
                        if let longest = machine.longest {
                            row(.longest, longest, machine)
                        }
                        if let farthest = machine.farthest {
                            Hairline()
                            row(.farthest, farthest, machine)
                        }
                        if let fastest = machine.fastest {
                            Hairline()
                            row(.fastest, fastest, machine)
                        }
                    }
                }
            }
            Text("From finished workouts here and in Apple Health. Fastest is the best average over a workout of at least 10 minutes.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func row(_ kind: RecordKind, _ activity: Activity, _ machine: MachineRecords) -> some View {
        let content = RecordRow(kind: kind, activity: activity, pace: machine.pace)
        if case .kesta = activity.origin, let id = UUID(uuidString: activity.id), receipts.contains(id) {
            NavigationLink(value: ReceiptLink(id: id)) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }
}

enum RecordKind {
    case longest
    case farthest
    case fastest

    var label: LocalizedStringResource {
        switch self {
        case .longest: "longest"
        case .farthest: "farthest"
        case .fastest: "fastest"
        }
    }
}

private struct RecordRow: View {
    let kind: RecordKind
    let activity: Activity
    let pace: PaceStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        AdaptiveRow(stacked: stacked) {
            Text(kind.label)
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : 96, alignment: .leading)
            Text(value)
                .font(.numeral(.title3))
                .foregroundStyle(KestaColor.ink)
            if !stacked { Spacer(minLength: Spacing.small) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: Spacing.xxSmall) {
                Text(activity.start, format: ProgressCopy.shortDate)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                if case .appleHealth(let source) = activity.origin {
                    Text("via \(source)")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var value: String {
        switch kind {
        case .longest:
            return ProgressCopy.total(Int(activity.seconds))
        case .farthest:
            return activity.meters.map { RecordFormat.distance($0, mode: activity.mode) } ?? "—"
        case .fastest:
            return activity.speed.map { RecordFormat.pace($0, style: pace) } ?? "—"
        }
    }
}

/// Distances and paces the way each sport counts them.
enum RecordFormat {
    /// Metres on the water and the erg, kilometres or miles elsewhere.
    static func distance(_ meters: Double, mode: CardioMode) -> String {
        switch mode {
        case .rower, .skiErg, .swim:
            return Measurement(value: meters.rounded(), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        default:
            let distance = RouteFormat.distance(meters)
            return "\(distance.value) \(String(localized: distance.unit))"
        }
    }

    /// "5:12 /km", "1:58 /500 m", "1:45 /100 m" or "28.4 km/h".
    static func pace(_ speed: Double, style: PaceStyle) -> String {
        switch style {
        case .perKilometre:
            guard let pace = RouteFormat.pace(speed) else { return "—" }
            return "\(pace.value) \(String(localized: pace.unit))"
        case .per500Metres:
            return String(localized: "\(ProgressCopy.clock(style.value(forSpeed: speed))) /500 m")
        case .per100Metres:
            return String(localized: "\(ProgressCopy.clock(style.value(forSpeed: speed))) /100 m")
        case .kilometresPerHour:
            let value = RouteFormat.speed(speed)
            return "\(value.value) \(String(localized: value.unit))"
        }
    }
}

/// Race times predicted from recent runs with Riegel's formula: a guide to what the training
/// is building, never shown as a measurement.
struct RacePredictionsSection: View {
    let predictions: [RacePrediction.Prediction]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            ProgressLabel(title: "race times · predicted")
            VStack(spacing: 0) {
                ForEach(Array(predictions.enumerated()), id: \.offset) { index, prediction in
                    if index > 0 { Hairline() }
                    PredictionRow(prediction: prediction)
                }
            }
            Text("Predicted from your closest recent run with Riegel's formula. Pacing and the day can move it a few percent either way.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Spacing.xSmall)
        }
    }
}

private struct PredictionRow: View {
    let prediction: RacePrediction.Prediction
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        AdaptiveRow(stacked: stacked) {
            Text(RaceDistance.name(prediction.meters))
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : 96, alignment: .leading)
            Text("about \(ProgressCopy.clock(prediction.seconds))")
                .font(.numeral(.title3))
                .foregroundStyle(KestaColor.ink)
            if !stacked { Spacer(minLength: Spacing.small) }
            Text("from \(RaceDistance.name(prediction.basis.meters)), \(Text(prediction.basis.date, format: ProgressCopy.shortDate))")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Names for race distances, and the distances Kesta predicts.
enum RaceDistance {
    static let predicted: [Double] = [5_000, 10_000, 21_097.5]

    /// "5 km", "half marathon", or a measured distance such as "6.2 km".
    static func name(_ meters: Double) -> String {
        if let standard = BestEffortDistance.allCases.first(where: { abs($0.meters - meters) < 1 }) {
            return String(localized: standard.name)
        }
        let distance = RouteFormat.distance(meters)
        return "\(distance.value) \(String(localized: distance.unit))"
    }
}
