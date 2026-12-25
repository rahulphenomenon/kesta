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
    /// Leaving a session that wouldn't save, to try again from Today.
    var onSaveLater: () -> Void = {}
    /// The session is thrown away: discard the workout too.
    var onDiscard: () -> Void = {}
    let onDone: () -> Void
    @State private var rating: EffortRating?
    @State private var adjustment: PlanAdjustment?
    @State private var note: DebriefNote?
    /// While a result is being typed, the bar steps aside so it can't cover the field.
    @State private var editing = false
    /// A fitness test's result has been saved, so VO2 max is up to date.
    @State private var testSaved = false
    /// Leaving a fitness test without its result: asked once, so it is never lost silently.
    @State private var confirmingLeave = false
    /// The session couldn't be written to this iPhone. Nothing about it is cleared until it is.
    @State private var saveFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Sessions shorter than this can be discarded instead of saved.
    static let discardableSeconds = 120

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                // The receipt feeds out from under a slot, once.
                VStack(spacing: 0) {
                    Capsule()
                        .fill(KestaColor.raised)
                        .frame(height: Spacing.small)
                        .zIndex(1)
                        .accessibilityHidden(true)
                    SessionReceipt(record: record, route: route, prints: true)
                        .padding(.horizontal, Spacing.small)
                        .padding(.top, -Spacing.xSmall)
                }

                if let test = benchmark {
                    TestResultCard(test: test, record: record, store: store) { _ in
                        testSaved = true
                    }
                }

                if rating != nil {
                    VStack(alignment: .leading, spacing: Spacing.large) {
                        CoachNoteCard(note: note?.text, source: note?.source, adjustment: adjustment, change: changeLine)
                        if let next = nextSession {
                            NextSessionLine(session: next)
                        }
                        HealthSaveStatus(state: healthWorkout)
                    }
                    .padding(.bottom, Spacing.xLarge)
                    .id("note")
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: Spacing.xLarge)))
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.xLarge)
            .padding(.bottom, Spacing.huge)
            .animation(reduceMotion ? nil : .kesta, value: rating)
            .animation(reduceMotion ? nil : .kestaFade, value: note?.text)
        }
        .onChange(of: note?.text) { _, value in
            guard value != nil else { return }
            withAnimation(reduceMotion ? nil : .kesta) { proxy.scrollTo("note", anchor: .bottom) }
        }
        }
        // Soft under the status bar; a firm bar under the rating tray, so the receipt never
        // reads through the choices.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .background(KestaColor.ground)
        .onPreferenceChange(EditingFieldKey.self) { value in
            withAnimation(reduceMotion ? nil : .kestaFade) { editing = value }
        }
        // The bar holds the optional rating above the one way out: Save.
        .safeAreaBar(edge: .bottom) {
            Group {
                if editing {
                    EmptyView()
                } else {
                    VStack(alignment: .leading, spacing: Spacing.medium) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("How did it feel?")
                                .font(.headline)
                                .foregroundStyle(KestaColor.ink)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: Spacing.small)
                            if rating == nil {
                                Text("optional")
                                    .font(.unit)
                                    .foregroundStyle(KestaColor.inkMuted)
                                    .transition(.opacity)
                            }
                        }
                        RatingPicker(selection: rating, enabled: rating == nil) { choice in
                            rate(choice)
                        }
                        if saveFailed {
                            Label("This session isn't saved yet. Your iPhone may be low on storage. Free up some space, then try again.", systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(KestaColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .transition(.opacity)
                        } else if needsTestResult {
                            Text("Save your test result above to update your VO2 max.")
                                .font(.footnote)
                                .foregroundStyle(KestaColor.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: Spacing.medium) {
                            if rating == nil, record.activeSeconds < Self.discardableSeconds {
                                // Barely started: most likely a false start, so it can go.
                                Button("Discard") {
                                    onDiscard()
                                    onDone()
                                }
                                .font(.subheadline)
                                .foregroundStyle(KestaColor.inkMuted)
                                .frame(minWidth: HitTarget.standard, minHeight: HitTarget.standard)
                            } else if saveFailed {
                                Button("Save later") {
                                    onSaveLater()
                                    onDone()
                                }
                                .font(.subheadline)
                                .foregroundStyle(KestaColor.inkMuted)
                                .frame(minWidth: HitTarget.standard, minHeight: HitTarget.standard)
                                .accessibilityHint(Text("Leaves the session on Today to save from there"))
                            }
                            // The note keeps writing and saves even if the athlete leaves first.
                            Button(saveFailed ? "Try again" : "Save", action: leave)
                                .buttonStyle(.primary)
                                .accessibilityHint(rating == nil ? Text("Saves the session without a rating") : Text("Saves the session"))
                        }
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.small)
            .animation(reduceMotion ? nil : .kesta, value: rating)
            .animation(reduceMotion ? nil : .kestaFade, value: saveFailed)
        }
        .sensoryFeedback(.success, trigger: rating)
        .confirmationDialog("Leave without a result?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Leave without a result", role: .destructive) { finish() }
            Button("Enter the result", role: .cancel) {}
        } message: {
            Text("Your VO2 max stays as it is until a test result is saved.")
        }
    }

    /// The fitness test this session ran, if it was one.
    private var benchmark: BenchmarkTest? {
        store.snapshot?.block.sessions.first(where: { $0.id == record.plannedSessionID })?.benchmark
    }

    /// A fitness test whose result hasn't been saved yet.
    private var needsTestResult: Bool { benchmark != nil && !testSaved }

    /// Saves and leaves, first asking when a test result would be left behind.
    private func leave() {
        if needsTestResult {
            confirmingLeave = true
        } else {
            finish()
        }
    }

    /// A rated session is already saved; an unrated one is saved now. Kai reports what it
    /// changed in the Coach thread either way.
    private func finish() {
        if rating == nil, !keep(record) { return }
        onDone()
    }

    /// Writes the session to the athlete's history. Only once it's there are the journal cleared
    /// and the workout saved; until then the screen stays, with a way to try again.
    private func keep(_ record: SessionRecord) -> Bool {
        guard store.complete(record) else {
            saveFailed = true
            AccessibilityNotification.Announcement(String(localized: "This session isn't saved yet.")).post()
            return false
        }
        saveFailed = false
        onKeep()
        return true
    }

    /// What the session changed, in Kai's words, once rated: the plan change, or for a fitness
    /// test, the VO2 max it measured and the target it set.
    private var changeLine: String? {
        guard rating != nil, let snapshot = store.snapshot else { return nil }
        if benchmark != nil {
            return testSaved
                ? KaiLines.afterTest(record, snapshot: snapshot)
                : String(localized: "Save your result above and I'll set your target from it.")
        }
        guard let done = snapshot.sessions.first(where: { $0.id == record.id }) else { return nil }
        return KaiLines.planChange(done, block: snapshot.block)
    }

    /// The next planned session that isn't done yet, after this one.
    private var nextSession: PlannedSession? {
        guard let sessions = store.snapshot?.block.sessions else { return nil }
        let today = Calendar.current.startOfDay(for: record.startedAt)
        return sessions
            .filter { $0.id != record.plannedSessionID && $0.date >= today && store.completed(for: $0.id) == nil }
            .min { $0.date < $1.date }
    }

    private func rate(_ choice: EffortRating) {
        guard rating == nil else { return }
        var rated = record
        rated.rating = choice
        guard keep(rated) else { return }
        withAnimation(reduceMotion ? nil : .kesta) { rating = choice }
        adjustment = store.snapshot?.sessions.first { $0.id == record.id }?.adjustment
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
            // A session with little or no hard work done gets an honest line written in code:
            // the model's note would credit it with fitness it didn't build.
            let written: DebriefNote
            if let honest = DebriefNote.honest(for: record) {
                written = honest
            } else {
                let result = await coach.debriefNote(context)
                written = DebriefNote(text: result.value, source: result.source)
            }
            note = written
            store.attachNote(written.text, source: written.source, to: record.id)
        }
    }
}

/// The coach's note after a session, and what wrote it.
struct DebriefNote: Equatable {
    var text: String
    var source: CoachSource

    /// A line written by the rules when something hurt or the athlete felt unwell, or an honest
    /// one for a session that did little of its hard work: no rep done, more than half skipped,
    /// or ended early. `nil` when the coach can write it.
    static func honest(for record: SessionRecord) -> DebriefNote? {
        if let safety = SessionLines.safetyDebrief(for: record) {
            return DebriefNote(text: safety, source: .rules)
        }
        let planned = record.plannedWorkReps
        let done = record.completedWorkReps
        let skipped = record.workSteps.filter(\.skipped).count
        let line: String
        if planned > 0, done == 0 {
            line = String(localized: "Short one today. Every bit counts, and your plan carries on.")
        } else if planned > 0, skipped * 2 > planned {
            line = String(localized: "Lighter than planned today. That's fine. Your plan carries on, and the next one is there when you're ready.")
        } else if record.endedEarly {
            line = String(localized: "You stopped early today, and that's fine. Every bit counts, and your plan carries on.")
        } else {
            return nil
        }
        return DebriefNote(text: line, source: .rules)
    }
}

/// What comes next: the day, the session and its shape, so the plan carries on.
private struct NextSessionLine: View {
    let session: PlannedSession

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("next")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(session.date, format: .dateTime.weekday(.abbreviated).day())
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: session))
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Spacer(minLength: Spacing.small)
                Text("\(session.displayMinutes) min")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            }
            StructureStrip(structure: session.structure)
                .frame(height: ShapeSize.row)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Whether the workout reached Apple Health. Said only once it has.
private struct HealthSaveStatus: View {
    let state: LiveSessionModel.HealthWorkout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch state {
            case .saved:
                Label {
                    Text("Saved to Apple Health")
                } icon: {
                    Image(systemName: "heart.text.square")
                        .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? nil : state)
                }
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
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text("how it felt")
                            .font(.unit)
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
            .padding(.top, Spacing.large)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// The session as done, printed as a receipt: the shape as planned with what was done over it,
/// the totals, each rep, heart rate with its source, the route, and any changes the coach made.
/// It prints in from the top once when `prints` is set, and is still with Reduce Motion.
struct SessionReceipt: View {
    let record: SessionRecord
    var route: [CLLocationCoordinate2D] = []
    var prints = false
    @State private var printed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            header
            DottedRule()
            ReceiptShape(record: record)
            DottedRule()
            totals
            if record.workSteps.count > 1 {
                DottedRule()
                reps
            }
            if record.heartRate.count > 3 {
                DottedRule()
                HeartRateTrace(samples: record.heartRate, isDemo: record.heartRateProvenance == .demo)
                    .frame(height: 64)
            }
            if route.count > 1 {
                RouteMap(route: route, distanceMeters: record.distanceMeters)
            }
            if !record.adaptations.isEmpty {
                DottedRule()
                changes
            }
            DottedRule()
                .id("receiptEnd")
            Text(record.endedAt, format: .dateTime.hour().minute())
                .font(.unit)
                .foregroundStyle(KestaColor.inkFaint)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.xLarge + ReceiptPaper.toothDepth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: ReceiptPaper())
        // Printing: the paper is revealed from the top while it feeds down out of the slot.
        .mask(alignment: .top) {
            Rectangle().scaleEffect(x: 1, y: printed ? 1 : 0, anchor: .top)
        }
        .offset(y: printed ? 0 : -Spacing.xxLarge)
        .onAppear {
            guard !printed else { return }
            guard prints, !reduceMotion else { printed = true; return }
            withAnimation(.easeOut(duration: 0.9)) { printed = true }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text("\(Text(record.startedAt, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Text(record.startedAt, format: .dateTime.hour().minute())) · \(Text(record.mode.name))")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
            Text(record.endedEarly ? "Ended early" : "Session done")
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Tally(value: printed ? Double(record.activeSeconds) : 0) {
                    Duration.seconds(Int($0)).formatted(.time(pattern: .minuteSecond))
                }
                .displayFont(size: 64)
                .foregroundStyle(KestaColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text("active")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .padding(.top, Spacing.small)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(Duration.seconds(record.activeSeconds), format: .units(allowed: [.hours, .minutes, .seconds], width: .wide)) active"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var totals: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if record.plannedWorkReps > 1 {
                ReceiptLine(label: "reps") {
                    HStack(spacing: 0) {
                        Tally(value: printed ? Double(record.completedWorkReps) : 0) { "\(Int($0))" }
                        Text(" of \(record.plannedWorkReps)")
                    }
                }
            }
            ReceiptLine(label: "planned", value: Text(Duration.seconds(record.planned.totalSeconds), format: .time(pattern: .minuteSecond)))
            if let meters = record.distanceMeters {
                let distance = RouteFormat.distance(meters)
                ReceiptLine(label: "distance", value: Text("\(distance.value) \(Text(distance.unit))"))
                if record.mode == .outdoorRide {
                    let speed = RouteFormat.speed(meters / Double(max(record.activeSeconds, 1)))
                    ReceiptLine(label: "speed", value: Text("\(speed.value) \(Text(speed.unit))"))
                } else if let pace = RouteFormat.pace(meters / Double(max(record.activeSeconds, 1))) {
                    ReceiptLine(label: "pace", value: Text("\(pace.value) \(Text(pace.unit))"))
                }
            }
            if let average = record.averageWorkHeartRate, record.plannedWorkReps == 0 || record.completedWorkReps > 0 {
                ReceiptLine(label: record.plannedWorkReps > 1 ? "rep heart rate" : "heart rate", value: {
                    HStack(spacing: 0) {
                        Tally(value: printed ? Double(average) : 0) { "\(Int($0))" }
                        Text(" bpm")
                    }
                })
            }
            ReceiptLine(label: "source", value: Text(record.heartRateSourceName))
        }
    }

    private var reps: some View {
        let reps = record.workSteps
        return VStack(spacing: 0) {
            HStack(spacing: Spacing.medium) {
                Text("rep").frame(minWidth: 24, alignment: .leading)
                Spacer()
                Text("time").frame(minWidth: 48, alignment: .trailing)
                Text("bpm").frame(minWidth: 32, alignment: .trailing)
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)
            .padding(.bottom, Spacing.xSmall)
            .accessibilityHidden(true)
            ForEach(Array(reps.enumerated()), id: \.offset) { index, rep in
                RepRow(number: index + 1, rep: rep, longest: reps.map { max($0.plannedSeconds, $0.actualSeconds) }.max() ?? 1)
            }
        }
    }

    private var changes: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("changes")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityAddTraits(.isHeader)
            ForEach(record.adaptations, id: \.atSecond) { adaptation in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Text(Duration.seconds(adaptation.atSecond), format: .time(pattern: .minuteSecond))
                        .font(.numeral(.footnote))
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(adaptation.line)
                        .font(.numeral(.footnote))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A number that counts to its value when the value changes under an animation.
@Animatable
struct Tally: View {
    var value: Double
    @AnimatableIgnored var format: (Double) -> String

    init(value: Double, format: @escaping (Double) -> String) {
        self.value = value
        self.format = format
    }

    var body: some View { Text(verbatim: format(value)) }
}

/// One receipt line: a lowercase label, dots, and the value at the right edge.
private struct ReceiptLine<Value: View>: View {
    let label: LocalizedStringResource
    @ViewBuilder let value: Value
    @Environment(\.dynamicTypeSize) private var typeSize

    init(label: LocalizedStringResource, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(label).foregroundStyle(KestaColor.inkMuted)
                    value.foregroundStyle(KestaColor.ink)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Text(label)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize()
                    DottedRule()
                        .frame(minWidth: Spacing.small)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    value
                        .foregroundStyle(KestaColor.ink)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
            }
        }
        .font(.numeral(.subheadline))
        .accessibilityElement(children: .combine)
    }
}

/// The session's shape as planned, in outline, with what was done filled in over it. A step
/// cut short, or skipped part way, fills as much of its bar as was done; one skipped before it
/// began stays empty.
private struct ReceiptShape: View {
    let record: SessionRecord
    @ScaledMetric(relativeTo: .title) private var height: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Canvas { context, size in
                let planned = record.planned.steps.filter { $0.seconds > 0 || $0.endsByAthlete }
                // Bars follow the steps as run when they line up with the plan, else the plan.
                let steps = record.steps
                let count = planned.count == steps.count ? steps.count : planned.count
                let weights = (0..<count).map { index -> CGFloat in
                    let step = planned[index]
                    let seconds = step.endsByAthlete ? max(steps[safe: index]?.actualSeconds ?? 600, 60) : step.seconds
                    return CGFloat(max(seconds, steps[safe: index]?.actualSeconds ?? 0))
                }
                let total = weights.reduce(0, +)
                guard total > 0 else { return }
                let gap: CGFloat = count > 40 ? 1 : 2
                let usable = size.width - gap * CGFloat(max(count - 1, 0))
                var x: CGFloat = 0
                for index in 0..<count {
                    let width = max(usable * weights[index] / total, 1)
                    let effort = planned[index].effort
                    let height = size.height * effort.profileHeight
                    let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
                    let radius = min(2, width / 2)
                    let shape = Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: 0.5, bottomTrailing: 0.5, topTrailing: radius))
                    context.stroke(shape, with: .color(KestaColor.inkFaint), lineWidth: 1)
                    if let done = steps[safe: index], done.actualSeconds > 0 {
                        let fraction = min(CGFloat(done.actualSeconds) / max(weights[index], 1), 1)
                        var filled = rect
                        filled.size.width = width * fraction
                        context.fill(Path(roundedRect: filled, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: 0.5, bottomTrailing: 0.5, topTrailing: radius)), with: .color(effort.color))
                    }
                    x += width + gap
                }
            }
            .frame(height: min(height, 120))
            HStack(spacing: Spacing.large) {
                legend(filled: false, title: "planned")
                legend(filled: true, title: "done")
                Spacer(minLength: 0)
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Planned \(SessionCopy.spokenStructure(record.planned)). Done: \(record.completedWorkReps) of \(record.plannedWorkReps) reps."))
    }

    private func legend(filled: Bool, title: LocalizedStringResource) -> some View {
        HStack(spacing: Spacing.xSmall) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(filled ? KestaColor.inkMuted : .clear)
                .stroke(KestaColor.inkFaint, lineWidth: 1)
                .frame(width: 10, height: 10)
            Text(title)
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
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
            Group {
                if rep.skipped {
                    // Said in words, not only by the faint bar.
                    Text("skipped")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                } else {
                    Text(Duration.seconds(rep.actualSeconds), format: .time(pattern: .minuteSecond))
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.ink)
                }
            }
            .frame(minWidth: 48, alignment: .trailing)
            Text(rep.skipped ? "--" : rep.averageHeartRate.map { "\($0)" } ?? "--")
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

/// Four ratings in a row as glass capsules; the chosen one fills with ink. At accessibility
/// sizes they stack, so each word stays whole.
private struct RatingPicker: View {
    let selection: EffortRating?
    let enabled: Bool
    let onSelect: (EffortRating) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.small))
            : AnyLayout(HStackLayout(spacing: Spacing.small))
        GlassEffectContainer(spacing: Spacing.small) {
            layout {
                ForEach(EffortRating.allCases, id: \.self) { rating in
                    let selected = rating == selection
                    Button {
                        onSelect(rating)
                    } label: {
                        Text(rating.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(selected ? KestaColor.ground : KestaColor.ink)
                            .frame(maxWidth: .infinity, minHeight: HitTarget.standard + Spacing.small)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(PressScale())
                    .glassEffect(selected ? .regular.tint(KestaColor.ink).interactive() : .regular.interactive(), in: .capsule)
                    .opacity(selection == nil || selected ? 1 : 0.4)
                    .disabled(!enabled)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// The coach's note as a message from Kai, with what wrote it and what the rules changed.
private struct CoachNoteCard: View {
    let note: String?
    let source: CoachSource?
    let adjustment: PlanAdjustment?
    /// What the session changed, as Kai says it. When set, it follows the note as a second
    /// message in place of the compact summary.
    var change: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .bottom, spacing: Spacing.small) {
                CoachAvatar(size: 30)
                    .opacity(note != nil && change != nil ? 0 : 1)
                    .accessibilityHidden(true)
                Group {
                    if let note {
                        ChatBubble(note, side: .coach, hasTail: change == nil)
                            .transition(.chatMessage(.coach, reduceMotion: reduceMotion))
                    } else {
                        VStack(alignment: .leading, spacing: Spacing.xSmall) {
                            TypingIndicator()
                            Text("Analyzing your workout…")
                                .font(.footnote)
                                .foregroundStyle(KestaColor.inkMuted)
                                .padding(.leading, ChatMetrics.tail + Spacing.medium)
                        }
                    }
                }
                Spacer(minLength: Spacing.xLarge)
            }
            if note != nil, let change {
                HStack(alignment: .bottom, spacing: Spacing.small) {
                    CoachAvatar(size: 30)
                        .accessibilityHidden(true)
                    ChatBubble(change, side: .coach)
                        .transition(.chatMessage(.coach, reduceMotion: reduceMotion))
                    Spacer(minLength: Spacing.xLarge)
                }
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                if let source, note != nil {
                    SourceBadge(source: source)
                }
                if change == nil, let adjustment, let line = adjustment.summary {
                    Label {
                        Text(line)
                    } icon: {
                        Image(systemName: "arrow.turn.down.right")
                    }
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 30 + Spacing.small + ChatMetrics.tail + Spacing.xSmall)
        }
        .animation(reduceMotion ? .chatFade : .chatMessage, value: note)
        .animation(reduceMotion ? .chatFade : .chatMessage, value: change)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(note.map { Text("Coach Kai: \($0) \(change ?? "")") } ?? Text("Coach Kai is analyzing your workout"))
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
        case .easyWeek: return "Easy sessions only for the next week"
        }
    }
}

extension SessionRecord {
    /// The unit under the heart-rate figure, saying when it was simulated.
    var heartRateUnit: LocalizedStringResource {
        let demo = heartRateProvenance == .demo
        switch (plannedWorkReps > 1, demo) {
        case (true, true): return "avg bpm in reps · demo"
        case (true, false): return "avg bpm in reps"
        case (false, true): return "avg bpm · demo"
        case (false, false): return "avg bpm"
        }
    }

    /// Where the heart rate came from, for the receipt: "apple health", "demo", "none".
    var heartRateSourceName: LocalizedStringResource {
        switch heartRateProvenance {
        case .measured: "apple health"
        case .estimated: "estimate"
        case .demo: "demo, simulated"
        case nil: "no heart rate"
        }
    }

    /// Average heart rate across work reps, when there was one.
    var averageWorkHeartRate: Int? {
        let readings = workSteps.filter { !$0.skipped }.compactMap(\.averageHeartRate)
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0, +) / readings.count
    }
}

extension ReceiptLine where Value == Text {
    init(label: LocalizedStringResource, value: Text) {
        self.label = label
        self.value = value
    }
}

#if DEBUG
extension SessionRecord {
    /// A finished 4 × 4 with the last rep cut short, demo heart rate and one change.
    static var preview: SessionRecord {
        let planned = SessionBuilder.norwegian4x4(reps: 4)
        var rep = 0
        let results = planned.steps.filter { $0.seconds > 0 }.map { step -> StepResult in
            if step.role == .work { rep += 1 }
            let short = step.role == .work && rep == 4
            return StepResult(role: step.role, effort: step.effort, plannedSeconds: step.seconds, actualSeconds: short ? step.seconds * 3 / 4 : step.seconds, skipped: false, averageHeartRate: step.role == .work ? 160 + rep * 3 : nil)
        }
        let samples = (0..<300).map { 120 + Int(40 * abs(sin(Double($0) / 24))) }
        return SessionRecord(
            plannedSessionID: nil, archetype: .norwegian4x4, mode: .indoorBike,
            startedAt: .now.addingTimeInterval(-2400), endedAt: .now,
            planned: planned, steps: results, heartRate: samples, heartRateProvenance: .demo,
            adaptations: [AdaptationRecord(trigger: .heartRateHigh, change: .shortenReps(percent: 25), atSecond: 1520, line: "Your heart rate is running high, so the last rep is a little shorter.")]
        )
    }
}

#Preview("Receipt") {
    ScrollView {
        SessionReceipt(record: .preview, prints: true)
            .padding(Spacing.page)
    }
    .background(KestaColor.ground)
}

#Preview("Receipt, large text") {
    ScrollView {
        SessionReceipt(record: .preview)
            .padding(Spacing.page)
    }
    .background(KestaColor.ground)
    .dynamicTypeSize(.accessibility3)
}
#endif
