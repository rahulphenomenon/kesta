import SwiftUI
import TrainingKit

// Workouts finished on the SPECS glasses: a receipt, a row for the day's list, and a detail
// screen. The glasses send totals, not every step, so these show only what came back, each
// value with its source.

extension LensMachine {
    var name: LocalizedStringResource {
        switch self {
        case .bike: "Bike"
        case .crossTrainer: "Cross trainer"
        case .treadmill: "Treadmill"
        }
    }

    var symbol: String {
        switch self {
        case .bike: CardioMode.indoorBike.symbol
        case .crossTrainer: CardioMode.elliptical.symbol
        case .treadmill: CardioMode.treadmill.symbol
        }
    }
}

extension GlassesSession.Source {
    var label: LocalizedStringResource {
        switch self {
        case .demo: "demo"
        case .watch: "watch"
        case .camera: "camera"
        }
    }
}

/// A workout from the glasses as a short receipt. `planned` draws the shape of the session it
/// finished, when it came from the plan.
struct GlassesReceipt: View {
    let session: GlassesSession
    var planned: SessionStructure?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(session.completed ? "done on your glasses" : "ended early on your glasses")
                } icon: {
                    Image(systemName: "eyeglasses")
                }
                Spacer(minLength: Spacing.small)
                Text(session.finishedAt, format: .dateTime.hour().minute())
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)

            if let planned {
                StructureStrip(structure: planned)
                    .frame(height: 48)
                    .opacity(session.completed ? 1 : 0.45)
                    .accessibilityHidden(true)
            }

            PerforatedRule()
            VStack(spacing: Spacing.small) {
                line("machine", Text(String(localized: session.machine.name).lowercased()))
                if session.isDemoWorkout {
                    line("workout", Text("\(session.workout) · demo"))
                }
                line("time", Text(Duration.seconds(session.activeSeconds).formatted(.time(pattern: .minuteSecond))))
                if session.intervalsPlanned > 0 {
                    line("intervals", Text(verbatim: "\(session.intervalsCompleted)/\(session.intervalsPlanned)"))
                }
                if let treadmill = session.treadmill {
                    line("distance", Text("\(Measurement(value: Double(treadmill.distanceM), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))) · \(Text(treadmill.source.label))"))
                    if treadmill.paceSecPerKm > 0 {
                        line("pace", Text("\(Duration.seconds(treadmill.paceSecPerKm).formatted(.time(pattern: .minuteSecond))) /km · \(Text(treadmill.source.label))"))
                    }
                }
                line("heart rate from", Text(session.heartRateSource.label))
            }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.large)
        .padding(.bottom, Spacing.large + Spacing.small)
        .background(KestaColor.surface, in: ReceiptPaper.receipt)
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: LocalizedStringResource, _ value: Text) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(KestaColor.inkMuted)
            Spacer(minLength: Spacing.small)
            value
                .foregroundStyle(KestaColor.ink)
                .multilineTextAlignment(.trailing)
        }
        .font(.numeral(.subheadline))
        .accessibilityElement(children: .combine)
    }
}

/// A workout from the glasses in a day's list: time, machine, name, minutes.
struct GlassesSessionRow: View {
    let session: GlassesSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.medium))
        layout {
            Text(session.finishedAt, format: .dateTime.hour().minute())
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? nil : 76, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Image(systemName: session.machine.symbol)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(width: 22)
                    .accessibilityLabel(Text(session.machine.name))
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(verbatim: session.workout)
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                    detail
                        .font(.numeral(.caption))
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
            Text("\(Duration.seconds(session.activeSeconds).formatted(.time(pattern: .minuteSecond)))")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var detail: Text {
        let intervals = Text("\(session.intervalsCompleted) of \(session.intervalsPlanned) intervals")
        let status = session.completed ? Text(verbatim: "") : Text(" · ended early")
        let demo = session.isDemoWorkout ? Text(" · demo workout") : Text(verbatim: "")
        return Text("\(intervals)\(status)\(demo) · heart rate \(Text(session.heartRateSource.label))")
    }
}

/// A planned session that was done on the glasses.
struct GlassesSessionDetail: View {
    let planned: PlannedSession
    let session: GlassesSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    DayLabel.text(for: planned.date)
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(SessionCopy.name(for: planned))
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                GlassesReceipt(session: session, planned: planned.structure)
                Text("The glasses send the time and intervals done, not each step, so this receipt is shorter than one from the iPhone.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension GlassesSession {
    static let previewKesta = GlassesSession(id: "a", machine: .bike, workout: "4 × 4 min", isDemoWorkout: false, activeSeconds: 2160, intervalsCompleted: 13, intervalsPlanned: 13, completed: true, heartRateSource: .demo, finishedAt: .now)
    static let previewDemo = GlassesSession(id: "b", machine: .treadmill, workout: "Fartlek", isDemoWorkout: true, activeSeconds: 245, intervalsCompleted: 5, intervalsPlanned: 7, completed: false, heartRateSource: .demo, finishedAt: .now, treadmill: TreadmillReading(source: .demo, speedKmh: 10.8, paceSecPerKm: 333, distanceM: 736, timeSec: 245))
}

#Preview("Receipt and rows") {
    ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            GlassesReceipt(session: .previewKesta, planned: SessionBuilder.norwegian4x4(reps: 4))
            GlassesReceipt(session: .previewDemo)
            VStack(spacing: 0) {
                GlassesSessionRow(session: .previewKesta)
                Hairline()
                GlassesSessionRow(session: .previewDemo)
            }
        }
        .padding()
    }
    .background(KestaColor.ground)
}

#Preview("Large text") {
    ScrollView {
        VStack(spacing: Spacing.xLarge) {
            GlassesReceipt(session: .previewDemo)
            GlassesSessionRow(session: .previewDemo)
        }
        .padding()
    }
    .background(KestaColor.ground)
    .dynamicTypeSize(.accessibility3)
}
