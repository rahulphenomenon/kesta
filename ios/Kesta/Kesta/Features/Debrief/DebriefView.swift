import CoachKit
import CoreLocation
import SwiftUI
import TrainingKit

/// Right after a session: what was done, how it felt, and what changes next.
struct DebriefView: View {
    let record: SessionRecord
    let store: TrainingStore
    let coach: any Coach
    /// The GPS route of an outdoor session.
    var route: [CLLocationCoordinate2D] = []
    /// The Apple Health workout for this session.
    var healthWorkout: LiveSessionModel.HealthWorkout = .none
    /// The session is kept: save the workout to Apple Health.
    var onKeep: () -> Void = {}
    /// The session is thrown away: discard the workout too.
    var onDiscard: () -> Void = {}
    let onDone: () -> Void
    @State private var rating: EffortRating?
    @State private var adjustment: PlanAdjustment?
    @State private var note: CoachResult<String>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Sessions shorter than this can be discarded instead of saved.
    static let discardableSeconds = 120

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                SessionReceipt(record: record, route: route)

                if let test = store.snapshot?.block.sessions.first(where: { $0.id == record.plannedSessionID })?.benchmark {
                    TestResultCard(test: test, record: record, store: store)
                }

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Text("How did it feel?")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    RatingPicker(selection: rating, enabled: rating == nil) { choice in
                        rate(choice)
                    }
                }

                if rating != nil {
                    CoachNoteCard(note: note?.value, source: note?.source, adjustment: adjustment)
                        .transition(.opacity)
                        .id("note")
                    HealthSaveStatus(state: healthWorkout)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.xLarge)
            .padding(.bottom, Spacing.huge)
            .animation(reduceMotion ? nil : .kesta, value: rating)
            .animation(reduceMotion ? nil : .kestaFade, value: note?.value)
        }
        .onChange(of: note?.value) { _, value in
            guard value != nil else { return }
            withAnimation(reduceMotion ? nil : .kesta) { proxy.scrollTo("note", anchor: .bottom) }
        }
        }
        .background(KestaColor.ground)
        .safeAreaBar(edge: .bottom) {
            Group {
                if rating == nil, record.activeSeconds < Self.discardableSeconds {
                    // Barely started: most likely a false start, so it isn't saved by default.
                    HStack(spacing: Spacing.small) {
                        Button("Discard") {
                            onDiscard()
                            onDone()
                        }
                        .buttonStyle(.secondary)
                        Button("Save") {
                            store.complete(record)
                            onKeep()
                            onDone()
                        }
                        .buttonStyle(.secondary)
                    }
                } else if rating == nil {
                    Button("Save without rating") {
                        store.complete(record)
                        onKeep()
                        onDone()
                    }
                    .buttonStyle(.secondary)
                } else {
                    // The note keeps writing and saves even if the athlete leaves first.
                    Button("Done", action: onDone)
                        .buttonStyle(.primary)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.small)
        }
        .sensoryFeedback(.success, trigger: rating)
    }

    private func rate(_ choice: EffortRating) {
        guard rating == nil else { return }
        var rated = record
        rated.rating = choice
        rating = choice
        adjustment = store.complete(rated)
        onKeep()
        Task {
            let context = DebriefContext(
                archetype: record.archetype,
                mode: record.mode,
                rating: choice,
                plannedReps: record.plannedWorkReps,
                completedReps: record.completedWorkReps,
                repSeconds: record.plannedWorkReps > 1 ? record.planned.steps.first { $0.role == .work }?.seconds : nil,
                adaptations: record.adaptations.map(\.trigger),
                endedEarly: record.endedEarly,
                adjustment: adjustment?.kind
            )
            let result = await coach.debriefNote(context)
            note = result
            store.attachNote(result.value, source: result.source, to: record.id)
        }
    }
}

/// Whether the workout reached Apple Health. Said only once it has.
private struct HealthSaveStatus: View {
    let state: LiveSessionModel.HealthWorkout

    var body: some View {
        Group {
            switch state {
            case .saved:
                Label("Saved to Apple Health", systemImage: "heart.text.square")
            case .failed:
                Label("Couldn't save to Apple Health. Check Kesta's access in the Health app.", systemImage: "exclamationmark.circle")
            case .none, .recording, .saving:
                EmptyView()
            }
        }
        .font(.numeral(.footnote))
        .foregroundStyle(KestaColor.inkMuted)
    }
}

/// A finished session, opened from Today or the plan.
struct CompletedSessionView: View {
    let completed: CompletedSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                SessionReceipt(record: completed.record, route: RouteStore.load(for: completed.record.id))
                if let rating = completed.record.rating {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text("How it felt")
                            .font(.numeral(.subheadline))
                            .foregroundStyle(KestaColor.inkMuted)
                        Text(rating.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(KestaColor.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
                if completed.note != nil || completed.adjustment != nil {
                    CoachNoteCard(note: completed.note, source: completed.noteSource, adjustment: completed.adjustment)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// The session as done: headline figures, the profile as it ran, each rep, and any changes.
struct SessionReceipt: View {
    let record: SessionRecord
    var route: [CLLocationCoordinate2D] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("\(Text(record.startedAt, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Text(record.mode.name))")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text(record.endedEarly ? "Ended early" : "Session done")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
            }

            StatRow {
                Stat(value: Duration.seconds(record.activeSeconds).formatted(.time(pattern: .minuteSecond)), unit: "time", style: .title)
                if let meters = record.distanceMeters {
                    let distance = RouteFormat.distance(meters)
                    Stat(value: distance.value, unit: distance.unit, style: .title)
                    if record.mode == .outdoorRide {
                        let speed = RouteFormat.speed(meters / Double(max(record.activeSeconds, 1)))
                        Stat(value: speed.value, unit: speed.unit, style: .title)
                    } else if let pace = RouteFormat.pace(meters / Double(max(record.activeSeconds, 1))) {
                        Stat(value: pace.value, unit: pace.unit, style: .title)
                    }
                }
                if record.plannedWorkReps > 1 {
                    Stat(value: "\(record.completedWorkReps)/\(record.plannedWorkReps)", unit: "reps", style: .title)
                }
                if let average = record.averageWorkHeartRate {
                    Stat(value: "\(average)", unit: record.heartRateUnit, style: .title)
                }
            }

            if route.count > 1 {
                RouteMap(route: route, distanceMeters: record.distanceMeters)
            }

            if record.heartRate.count > 3 {
                HeartRateTrace(samples: record.heartRate, isDemo: record.heartRateProvenance == .demo)
                    .frame(height: 72)
            }

            let reps = record.workSteps
            if reps.count > 1 {
                VStack(spacing: 0) {
                    HStack(spacing: Spacing.medium) {
                        Text("rep").frame(width: 24, alignment: .leading)
                        Spacer()
                        Text("time").frame(minWidth: 48, alignment: .trailing)
                        Text("bpm").frame(minWidth: 32, alignment: .trailing)
                    }
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityHidden(true)
                    ForEach(Array(reps.enumerated()), id: \.offset) { index, rep in
                        RepRow(number: index + 1, rep: rep, longest: reps.map(\.plannedSeconds).max() ?? 1)
                        if index < reps.count - 1 { DottedRule() }
                    }
                }
            }

            if !record.adaptations.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    ForEach(record.adaptations, id: \.atSecond) { adaptation in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                            Text(Duration.seconds(adaptation.atSecond), format: .time(pattern: .minuteSecond))
                                .font(.numeral(.subheadline))
                                .foregroundStyle(KestaColor.signal)
                            Text(adaptation.line)
                                .font(.subheadline)
                                .foregroundStyle(KestaColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

private struct RepRow: View {
    let number: Int
    let rep: StepResult
    let longest: Int

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text("\(number)")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(width: 24, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(KestaColor.hairline)
                        .frame(width: proxy.size.width * CGFloat(rep.plannedSeconds) / CGFloat(max(longest, 1)))
                    Capsule().fill(rep.skipped ? KestaColor.inkFaint : KestaColor.ink)
                        .frame(width: proxy.size.width * CGFloat(rep.actualSeconds) / CGFloat(max(longest, 1)))
                }
            }
            .frame(height: 4)
            Text(Duration.seconds(rep.actualSeconds), format: .time(pattern: .minuteSecond))
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.ink)
                .frame(minWidth: 48, alignment: .trailing)
            Text(rep.averageHeartRate.map { "\($0)" } ?? "--")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: 32, alignment: .trailing)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rep \(number), \(Duration.seconds(rep.actualSeconds), format: .units(allowed: [.minutes, .seconds], width: .wide))\(rep.skipped ? ", skipped" : "")"))
    }
}

/// A receipt-style dotted divider.
struct DottedRule: View {
    var body: some View {
        Line()
            .stroke(KestaColor.hairline, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    nonisolated private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: 0, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

/// Heart rate over the session as a single hairline, with its range printed once.
private struct HeartRateTrace: View {
    let samples: [Int]
    let isDemo: Bool

    var body: some View {
        let low = samples.min() ?? 0
        let high = samples.max() ?? 1
        // At least a 40 bpm range, so a steady session draws as steady, not as noise.
        let floor = min(low, (low + high) / 2 - 20)
        let ceiling = max(high, floor + 40)
        HStack(alignment: .top, spacing: Spacing.small) {
            Canvas { context, size in
                let span = CGFloat(ceiling - floor)
                var path = Path()
                for (index, sample) in samples.enumerated() {
                    let x = size.width * CGFloat(index) / CGFloat(max(samples.count - 1, 1))
                    let y = size.height - size.height * CGFloat(sample - floor) / span
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(KestaColor.ink), style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
            }
            VStack(alignment: .trailing) {
                Text("\(high)")
                Spacer()
                Text("\(low)")
            }
            .font(.numeral(.caption2))
            .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDemo ? Text("Heart rate, simulated, from \(low) to \(high) beats per minute") : Text("Heart rate from \(low) to \(high) beats per minute"))
    }
}

/// Four ratings in a row; the chosen one fills.
private struct RatingPicker: View {
    let selection: EffortRating?
    let enabled: Bool
    let onSelect: (EffortRating) -> Void

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForEach(EffortRating.allCases, id: \.self) { rating in
                let selected = rating == selection
                Button {
                    onSelect(rating)
                } label: {
                    Text(rating.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? KestaColor.ground : KestaColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(selected ? KestaColor.ink : KestaColor.surface, in: .rect(cornerRadius: Radius.small + 4))
                        .opacity(selection == nil || selected ? 1 : 0.4)
                }
                .buttonStyle(PressScale())
                .disabled(!enabled)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// The coach's note and what the rules changed in the plan.
private struct CoachNoteCard: View {
    let note: String?
    let source: CoachSource?
    let adjustment: PlanAdjustment?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if let note {
                Text(note)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: Spacing.small) {
                    ProgressView().controlSize(.small)
                    Text("Writing your note")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            if let adjustment, let line = adjustment.summary {
                DottedRule()
                Text(line)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let source, note != nil {
                SourceBadge(source: source)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

extension EffortRating {
    var name: LocalizedStringResource {
        switch self {
        case .easy: "Easy"
        case .right: "Right"
        case .hard: "Hard"
        case .tooHard: "Too hard"
        }
    }
}

extension PlanAdjustment {
    /// One line on what changed: "Thu 26 Nov: 4 reps → 3". `nil` when nothing changed.
    var summary: LocalizedStringResource? {
        let day = sessionDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        switch kind {
        case .asPlanned: return nil
        case .repeatSession: return "\(day): repeats this session"
        case .fewerReps(let from, let to): return "\(day): \(from) reps → \(to)"
        case .moreRecovery(let seconds): return "\(day): +\(seconds) s rest between reps"
        }
    }
}

extension SessionRecord {
    /// The unit under the heart-rate figure, saying when it was simulated.
    var heartRateUnit: LocalizedStringResource {
        let demo = heartRateProvenance == .demo
        switch (plannedWorkReps > 1, demo) {
        case (true, true): return "rep bpm · demo"
        case (true, false): return "rep bpm"
        case (false, true): return "avg bpm · demo"
        case (false, false): return "avg bpm"
        }
    }

    /// Average heart rate across work reps, when there was one.
    var averageWorkHeartRate: Int? {
        let readings = workSteps.compactMap(\.averageHeartRate)
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0, +) / readings.count
    }
}
