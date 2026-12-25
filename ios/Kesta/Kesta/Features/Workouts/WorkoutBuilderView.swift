import ProductKit
import SwiftUI
import TrainingKit

/// Build a workout: a warm-up, a main set, a cool-down, on one machine. The shape draws as you
/// build, and the rules say what they changed before anything runs (`TrainingRules.check`).
struct WorkoutBuilderView: View {
    let store: TrainingStore
    /// Runs the workout now, as today's session outside the plan.
    let onStart: (PlannedSession) -> Void
    @State private var workout: CustomWorkout
    @State private var saved: CustomWorkout?
    @State private var choosingDay = false
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var pending: PendingPlanEdit?
    @State private var refusal: LocalizedStringResource?
    @State private var placed: Date?
    /// The workout as it was last kept somewhere: as it was opened, saved, or put in the plan.
    @State private var kept: CustomWorkout
    @State private var confirmingLeave = false
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(workout: CustomWorkout, store: TrainingStore, isSaved: Bool, onStart: @escaping (PlannedSession) -> Void) {
        self.store = store
        self.onStart = onStart
        _workout = State(initialValue: workout)
        _saved = State(initialValue: isSaved ? workout : nil)
        _kept = State(initialValue: workout)
    }

    private var profile: AthleteProfile? { store.snapshot?.profile }

    private var checked: CheckedWorkout? {
        profile.map { TrainingRules.check(workout, for: $0, on: .now) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                if let checked { preview(checked) }
                basics
                mainSet
                ends
                if saved != nil {
                    SettingsGroup("library") {
                        ActionRow(title: "Delete this workout", destructive: true) { confirmingDelete = true }
                    }
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationTitle(workout.name.isEmpty ? String(localized: "New workout") : workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) { actions }
        // Leaving with changes asks first, by the button or by pulling the sheet down.
        .navigationBarBackButtonHidden(hasChanges)
        .interactiveDismissDisabled(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", systemImage: "chevron.backward") { confirmingLeave = true }
                        .confirmationDialog("Keep this workout?", isPresented: $confirmingLeave, titleVisibility: .visible) {
                            Button("Save") {
                                save()
                                dismiss()
                            }
                            Button("Discard changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
            }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete this workout", role: .destructive) {
                if let saved { store.deleteWorkout(saved.id) }
                dismiss()
            }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Sessions you've done with it, and any in your plan, stay.")
        }
        .sheet(isPresented: $choosingDay) { dayPicker }
        .sheet(item: $pending) { pending in
            PlanChangeSheet(pending: pending) {
                store.apply(pending.result, title: pending.title)
                placed = day
                kept = workout
            }
        }
        .tint(KestaColor.ink)
    }

    // MARK: Preview

    private func preview(_ checked: CheckedWorkout) -> some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            StructureStrip(structure: checked.structure)
                .frame(height: ShapeSize.card)
                .animation(reduceMotion ? nil : .kesta, value: checked.structure)
                .accessibilityLabel(Text(SessionCopy.spokenStructure(checked.structure)))
            StatRow {
                Stat(value: "\(checked.structure.totalMinutes)", unit: "min")
                Stat(value: "\(checked.structure.hardSeconds / 60)", unit: "min hard")
                Stat(value: String(localized: checked.structure.peakEffort.name).lowercased(), unit: "peak · \(String(localized: checked.structure.peakEffort.rpeLabel).lowercased())")
            }
            ForEach(Array(checked.adjustments.enumerated()), id: \.offset) { _, adjustment in
                Text(adjustment.message)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    // MARK: Sections

    private var basics: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            GroupLabel("workout")
            VStack(spacing: 0) {
                TextField("Name", text: $workout.name, prompt: Text("Name (optional)").foregroundStyle(KestaColor.inkMuted))
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .submitLabel(.done)
                    .frame(minHeight: HitTarget.standard)
                Hairline()
                HStack {
                    Text("Machine")
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                    Spacer(minLength: Spacing.small)
                    Picker("Machine", selection: $workout.mode) {
                        ForEach(machines, id: \.self) { mode in
                            Label { Text(mode.name) } icon: { Image(systemName: mode.symbol) }
                                .tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                .frame(minHeight: HitTarget.standard)
            }
        }
    }

    /// The athlete's machines first, then the rest.
    private var machines: [CardioMode] {
        let mine = profile?.modes ?? []
        return CardioMode.allCases.filter { mine.contains($0) } + CardioMode.allCases.filter { !mine.contains($0) }
    }

    private var mainSet: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            GroupLabel("main set")
            Picker("Main set", selection: kindBinding) {
                Text("Steady").tag(MainKind.continuous)
                Text("Intervals").tag(MainKind.intervals)
            }
            .pickerStyle(.segmented)
            VStack(spacing: 0) {
                switch workout.main {
                case .continuous:
                    StepperRow(title: "Duration", values: Self.durationMinutes, value: continuousMinutes, format: { Self.minutes($0) })
                    Hairline()
                    EffortRow(title: "Effort", options: EffortLevel.allCases, selection: continuousEffort)
                case .intervals(let set):
                    StepperRow(title: "Reps", values: Array(CustomWorkout.Limits.reps), value: intervals(\.reps), format: { "\($0)" })
                    Hairline()
                    StepperRow(title: "Each rep", values: Self.workSeconds, value: intervals(\.workSeconds), format: { Self.duration($0) })
                    Hairline()
                    EffortRow(title: "Rep effort", options: EffortLevel.allCases, selection: intervals(\.workEffort))
                    Hairline()
                    StepperRow(title: "Recovery", values: Self.recoverySeconds, value: intervals(\.recoverySeconds), format: { $0 == 0 ? String(localized: "none") : Self.duration($0) })
                    if set.recoverySeconds > 0 {
                        Hairline()
                        EffortRow(title: "Recovery effort", options: Array(EffortLevel.allCases.filter { CustomWorkout.Limits.recoveryEfforts.contains($0) }), selection: intervals(\.recoveryEffort))
                    }
                    Hairline()
                    StepperRow(title: "Sets", values: Array(CustomWorkout.Limits.sets), value: intervals(\.sets), format: { "\($0)" })
                    if set.sets > 1 {
                        Hairline()
                        StepperRow(title: "Rest between sets", values: Self.setRestSeconds, value: intervals(\.setRestSeconds), format: { Self.duration($0) })
                    }
                }
            }
        }
    }

    private var ends: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            GroupLabel("before and after")
            VStack(spacing: 0) {
                StepperRow(title: "Warm-up", values: Array(CustomWorkout.Limits.warmUpMinutes), value: $workout.warmUpMinutes, format: { Self.minutes($0) })
                Hairline()
                StepperRow(title: "Cool-down", values: Array(CustomWorkout.Limits.coolDownMinutes), value: $workout.coolDownMinutes, format: { Self.minutes($0) })
            }
            Text("Hard work gets at least an 8-minute warm-up and a 5-minute cool-down.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Spacing.xSmall)
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: Spacing.small) {
            if let placed {
                Text("In your plan on \(Text(placed, format: .dateTime.weekday(.wide).day().month(.wide))).")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            Button("Start now") {
                guard let checked else { return }
                onStart(TrainingRules.session(for: checked, on: .now))
            }
            .buttonStyle(.primary)
            .disabled(checked == nil)
            HStack(spacing: Spacing.small) {
                Button(isSaved ? "Saved" : "Save", action: save)
                    .buttonStyle(.secondary)
                    .disabled(isSaved)
                Button("Add to plan") { choosingDay = true }
                    .buttonStyle(.secondary)
                    .disabled(checked == nil)
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
    }

    private var isSaved: Bool { saved == workout }
    /// Something here would be lost by leaving.
    private var hasChanges: Bool { workout != kept }

    private func save() {
        var copy = workout.limited
        copy.updatedAt = .now
        if store.snapshot?.library.contains(where: { $0.id == copy.id }) != true { store.track(.workoutBuilt) }
        store.saveWorkout(copy)
        workout = copy
        saved = copy
        kept = copy
    }

    /// Choose a day in the plan; the rules check it, and the change shows before it applies.
    private var dayPicker: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Spacing.large) {
                DatePicker("Day", selection: $day, in: dayRange, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Text("It takes the place of that day's session, or fills a free day.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if let refusal {
                    Label { Text(refusal) } icon: { Image(systemName: "exclamationmark.circle") }
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .background(KestaColor.ground)
            .navigationTitle("Add to plan")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaBar(edge: .bottom) {
                Button("Review the change") { review() }
                    .buttonStyle(.primary)
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { choosingDay = false }
                }
            }
            .onChange(of: day) { refusal = nil }
        }
        .presentationDetents([.large])
        .presentationBackground(KestaColor.ground)
        .tint(KestaColor.ink)
    }

    /// Today to the block's last day.
    private var dayRange: ClosedRange<Date> {
        let today = Calendar.current.startOfDay(for: .now)
        let end = store.snapshot?.block.endDate.map { max($0, today) } ?? today
        return today...end
    }

    private func review() {
        guard let checked else { return }
        let session = TrainingRules.session(for: checked, on: day)
        let edit = PlanEdit.place(session, on: day)
        switch store.preview(edit) {
        case .success(let result):
            choosingDay = false
            pending = PendingPlanEdit(title: edit.title, result: result)
        case .failure(let reason):
            refusal = reason.message
        }
    }

    // MARK: Bindings

    private enum MainKind: Hashable {
        case continuous
        case intervals
    }

    private var kindBinding: Binding<MainKind> {
        Binding<MainKind> {
            if case .intervals = workout.main { return MainKind.intervals }
            return MainKind.continuous
        } set: { kind in
            switch (kind, workout.main) {
            case (.continuous, .intervals):
                workout.main = .continuous(minutes: 40, effort: .easy)
            case (.intervals, .continuous):
                workout.main = .intervals(.init(reps: 4, workSeconds: 240, workEffort: .hard, recoverySeconds: 180))
            default:
                break
            }
        }
    }

    private var continuousMinutes: Binding<Int> {
        Binding<Int> {
            if case .continuous(let minutes, _) = workout.main { return minutes }
            return 40
        } set: { minutes in
            if case .continuous(_, let effort) = workout.main { workout.main = .continuous(minutes: minutes, effort: effort) }
        }
    }

    private var continuousEffort: Binding<EffortLevel> {
        Binding<EffortLevel> {
            if case .continuous(_, let effort) = workout.main { return effort }
            return EffortLevel.easy
        } set: { effort in
            if case .continuous(let minutes, _) = workout.main { workout.main = .continuous(minutes: minutes, effort: effort) }
        }
    }

    private func intervals<Value>(_ keyPath: WritableKeyPath<CustomWorkout.Intervals, Value>) -> Binding<Value> {
        Binding {
            if case .intervals(let set) = workout.main { return set[keyPath: keyPath] }
            return CustomWorkout.Intervals(reps: 4, workSeconds: 240, workEffort: .hard, recoverySeconds: 180)[keyPath: keyPath]
        } set: { value in
            if case .intervals(var set) = workout.main {
                set[keyPath: keyPath] = value
                workout.main = .intervals(set)
            }
        }
    }

    // MARK: Values

    static let durationMinutes = Array(stride(from: 5, through: 180, by: 5))
    static let workSeconds = [10, 15, 20, 30, 40, 45, 60, 75, 90, 120, 150, 180, 240, 300, 360, 420, 480, 600, 720, 900, 1200, 1500, 1800]
    static let recoverySeconds = [0, 10, 15, 20, 30, 45, 60, 90, 120, 150, 180, 240, 300, 420, 600]
    static let setRestSeconds = [60, 90, 120, 180, 240, 300, 420, 600]

    static func minutes(_ value: Int) -> String {
        String(localized: "\(value) min")
    }

    static func duration(_ seconds: Int) -> String {
        SessionCopy.duration(seconds)
    }
}

extension WorkoutAdjustment {
    var message: LocalizedStringResource {
        switch self {
        case .warmUpLengthened(let minutes): "Warm-up set to \(minutes) min. Hard work needs at least that."
        case .coolDownLengthened(let minutes): "Cool-down set to \(minutes) min, the least after hard work."
        case .effortCapped(let level): "Capped at \(level.name) until a doctor clears you for harder work. You can change that in Settings."
        case .veryHardEased: "Very hard reps eased to Hard. They open up after the beginner level."
        }
    }
}

/// A value stepped through a fixed list, with its label on the left and − and + on the right.
struct StepperRow: View {
    let title: LocalizedStringResource
    let values: [Int]
    @Binding var value: Int
    let format: (Int) -> String

    private var index: Int {
        values.enumerated().min { abs($0.element - value) < abs($1.element - value) }?.offset ?? 0
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text(title)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Spacing.small)
            Text(format(value))
                .font(.numeral(.body))
                .foregroundStyle(KestaColor.ink)
                .contentTransition(.numericText())
            HStack(spacing: Spacing.xSmall) {
                step(symbol: "minus", enabled: index > 0) { value = values[index - 1] }
                step(symbol: "plus", enabled: index < values.count - 1) { value = values[index + 1] }
            }
        }
        .frame(minHeight: HitTarget.standard)
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(format(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if index < values.count - 1 { value = values[index + 1] }
            case .decrement: if index > 0 { value = values[index - 1] }
            @unknown default: break
            }
        }
    }

    private func step(symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(enabled ? KestaColor.ink : KestaColor.inkFaint)
                .frame(width: HitTarget.standard, height: HitTarget.standard)
                .background(KestaColor.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
    }
}

/// An effort chosen from a menu, said with its word and RPE.
struct EffortRow: View {
    let title: LocalizedStringResource
    let options: [EffortLevel]
    @Binding var selection: EffortLevel

    var body: some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
            Spacer(minLength: Spacing.small)
            Picker(selection: $selection) {
                ForEach(options, id: \.self) { level in
                    Text("\(Text(level.name)) · \(Text(level.rpeLabel))").tag(level)
                }
            } label: {
                Text(title)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .frame(minHeight: HitTarget.standard)
    }
}

#Preview("New intervals") {
    NavigationStack {
        WorkoutBuilderView(
            workout: CustomWorkout(name: "", mode: .rower, warmUpMinutes: 2, main: .intervals(.init(reps: 5, workSeconds: 180, workEffort: .hard, recoverySeconds: 120)), coolDownMinutes: 0),
            store: TrainingStore(fileURL: URL.temporaryDirectory.appending(path: "preview-training.json")),
            isSaved: false,
            onStart: { _ in }
        )
    }
}
