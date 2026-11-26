import SwiftUI
import TrainingKit

/// Picks the test for a fitness-test session, from the tests the athlete's equipment allows.
struct TestChooser: View {
    let session: PlannedSession
    let store: TrainingStore

    var body: some View {
        if let current = session.benchmark, let profile = store.snapshot?.profile {
            let capped = TrainingRules.intensityCap(for: profile) < .hard
            let tests = BenchmarkTest.available(for: profile.modes, capped: capped)
            VStack(alignment: .leading, spacing: Spacing.small) {
                if tests.count > 1 {
                    Text("Choose your test")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KestaColor.inkMuted)
                    FlowRow(tests) { test in
                        ChoiceChip(title: test.title, isSelected: test == current) {
                            choose(test, profile: profile, capped: capped)
                        }
                    }
                }
                Text(current.instructions)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func choose(_ test: BenchmarkTest, profile: AthleteProfile, capped: Bool) {
        store.updateSession(session.id) { planned in
            planned.benchmark = test
            planned.mode = test.mode(from: profile.modes)
            planned.structure = TrainingRules.clamp(test.structure, to: TrainingRules.intensityCap(for: profile))
        }
    }
}

/// After a fitness test: the result, which becomes a VO2 max estimate labelled with the test.
struct TestResultCard: View {
    let test: BenchmarkTest
    let record: SessionRecord
    let store: TrainingStore
    /// Called once the result is saved and VO2 max is updated.
    var onSave: (FitnessEstimate) -> Void = { _ in }
    @State private var distance = ""
    @State private var minutes = ""
    @State private var seconds = ""
    @State private var heartRate = ""
    @State private var watts = ""
    @State private var saved: FitnessEstimate?
    @State private var invalid = false
    @FocusState private var focus: InputField?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var usesMetric: Bool { Locale.current.measurementSystem == .metric }

    var body: some View {
        Group {
            if let saved {
                ResultStub(test: test, estimate: saved, start: store.snapshot?.block.startingFitness)
                    .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text("Your result")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(KestaColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(test.title)
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                    fields
                    if invalid {
                        Label("That's outside what this test can score. Check the numbers.", systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(KestaColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Save result", action: save)
                        .buttonStyle(.secondary)
                        .disabled(!canSave)
                }
            }
        }
        .onAppear(perform: prefill)
    }

    @ViewBuilder private var fields: some View {
        switch test {
        case .cooper12Minute:
            NumberField(label: "Distance", text: $distance, unit: usesMetric ? "m" : "mi", allowsDecimal: !usesMetric, field: .cooperDistance, focus: $focus)
        case .oneAndHalfMile, .rockportWalk:
            HStack(spacing: Spacing.small) {
                NumberField(label: "Minutes", text: $minutes, unit: "min", field: .mileMinutes, focus: $focus)
                NumberField(label: "Seconds", text: $seconds, unit: "s", field: .mileSeconds, focus: $focus)
            }
            if test == .rockportWalk {
                NumberField(label: "Heart rate at the end", text: $heartRate, unit: "bpm", field: .hrMax, focus: $focus)
            }
        case .cyclingRamp:
            NumberField(label: "Last full minute", text: $watts, unit: "W", field: .weight, focus: $focus)
        }
    }

    private var canSave: Bool {
        switch test {
        case .cooper12Minute: !distance.isEmpty
        case .oneAndHalfMile: !minutes.isEmpty
        case .rockportWalk: !minutes.isEmpty && !heartRate.isEmpty
        case .cyclingRamp: !watts.isEmpty
        }
    }

    /// Fills what the session measured: the test's time, and heart rate when it was measured.
    private func prefill() {
        guard let step = record.steps.first(where: { $0.role == .work }) else { return }
        if test == .cooper12Minute, let meters = step.distanceMeters, meters > 0 {
            distance = usesMetric ? String(Int(meters.rounded())) : (meters / 1609.344).formatted(.number.precision(.fractionLength(2)))
        }
        if test == .oneAndHalfMile || test == .rockportWalk, step.actualSeconds > 0 {
            minutes = String(step.actualSeconds / 60)
            seconds = String(step.actualSeconds % 60)
        }
        if test == .rockportWalk, record.heartRateProvenance != .demo, let end = step.peakHeartRate {
            heartRate = String(end)
        }
    }

    private func number(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

    private func save() {
        let result: BenchmarkResult? = switch test {
        case .cooper12Minute: number(distance).map { .cooper(distanceMeters: usesMetric ? $0 : $0 * 1609.344) }
        case .oneAndHalfMile: number(minutes).map { .oneAndHalfMile(minutes: $0 + (number(seconds) ?? 0) / 60) }
        case .rockportWalk: number(minutes).flatMap { m in Int(heartRate).map { .rockport(minutes: m + (number(seconds) ?? 0) / 60, endHeartRate: $0) } }
        case .cyclingRamp: number(watts).map { .ramp(peakWatts: $0) }
        }
        guard let profile = store.snapshot?.profile, let result,
              let vo2 = result.vo2Max(for: profile, on: .now)
        else {
            invalid = true
            return
        }
        let estimate = FitnessEstimate(vo2Max: vo2, source: .benchmark(test), measuredAt: .now)
        if let planned = record.plannedSessionID { store.recordFitness(estimate, fromSession: planned) }
        withAnimation(reduceMotion ? nil : .kesta) { saved = estimate }
        onSave(estimate)
    }
}

/// A saved test result, torn off like the receipt above it: VO2 max as the one big number,
/// the change since the block began, and where the estimate came from.
private struct ResultStub: View {
    let test: BenchmarkTest
    let estimate: FitnessEstimate
    let start: FitnessEstimate?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text("fitness test · \(Text(test.title))")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(estimate.vo2Max, format: .number.precision(.fractionLength(1)))
                    .displayFont(size: 64)
                    .foregroundStyle(KestaColor.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("vo2 max")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .accessibilityElement(children: .combine)
            if let start, start != estimate {
                let change = estimate.vo2Max - start.vo2Max
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Text(change, format: .number.precision(.fractionLength(1)).sign(strategy: .always()))
                        .font(.numeral(.headline))
                        .foregroundStyle(KestaColor.ink)
                    Text("since the block began, from \(Text(start.vo2Max, format: .number.precision(.fractionLength(1))))")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
            DottedRule()
            Text("An estimate from a published formula, \(Text(estimate.measuredAt, format: .dateTime.day().month(.abbreviated))).")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.xLarge + ReceiptPaper.toothDepth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: ReceiptPaper())
    }
}
