import CoachKit
import SwiftUI
import TrainingKit

/// A plan change waiting for the athlete's go-ahead.
struct PendingPlanEdit: Identifiable {
    let id = UUID()
    let title: String
    let result: PlanEditResult
    /// Which path read the athlete's words, when a model did. `nil` for edits made by hand.
    var source: CoachSource? = nil
}

// MARK: - Talk to the plan

/// "Tell Kesta what changed": the athlete's words become one edit, the rules check it, and the
/// change is shown before anything happens.
struct AskThePlan: View {
    let store: TrainingStore
    @Binding var pending: PendingPlanEdit?
    @State private var text = ""
    @State private var state: AskState = .idle
    @FocusState private var focused: Bool
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum AskState: Equatable {
        case idle
        case reading
        case message(LocalizedStringResource)
    }

    private let suggestions: [LocalizedStringResource] = [
        "I'm away next Monday to Wednesday",
        "Add swimming",
        "Move Saturday's session to Sunday",
        "Only 40 minutes per session",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.small) {
                TextField("Tell Kesta what changed", text: $text, axis: .vertical)
                    .lineLimit(1...3)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(submit)
                    // A vertical field takes Return as a new line; here Return sends.
                    .onChange(of: text) { _, typed in
                        if typed.hasSuffix("\n") {
                            text = String(typed.dropLast()).trimmingCharacters(in: .whitespaces)
                            submit()
                        }
                    }
                    .disabled(state == .reading)
                Button(action: submit) {
                    Group {
                        if state == .reading {
                            ProgressView().tint(KestaColor.ground)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.headline)
                        }
                    }
                    .foregroundStyle(KestaColor.ground)
                    .frame(width: HitTarget.standard, height: HitTarget.standard)
                    .background(canSend || state == .reading ? KestaColor.ink : KestaColor.inkFaint, in: .circle)
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend)
                .accessibilityLabel(Text("Change the plan"))
            }
            .padding(.leading, Spacing.large)
            .padding(.trailing, Spacing.xSmall)
            .padding(.vertical, Spacing.xSmall)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(focused ? KestaColor.inkMuted : KestaColor.hairline))

            switch state {
            case .message(let message):
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            case .reading:
                Text("Reading that…")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .transition(.opacity)
            case .idle:
                if focused, text.isEmpty {
                    FlowRow(suggestions.map { String(localized: $0) }) { suggestion in
                        ChoiceChip(title: "\(suggestion)", isSelected: false, isNumeric: false) {
                            text = suggestion
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .kestaFade, value: state)
        .animation(reduceMotion ? nil : .kestaFade, value: focused)
        // Load the on-device model while the athlete types, so the answer comes quickly.
        .onChange(of: focused) { _, isFocused in
            if isFocused { Task { await environment.coach.prewarm() } }
        }
    }

    private var canSend: Bool { state != .reading && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func submit() {
        guard canSend, let snapshot = store.snapshot else { return }
        focused = false
        state = .reading
        let request = PlanEditRequest(
            text: text,
            today: .now,
            machines: snapshot.profile.modes,
            weekdays: snapshot.profile.availability.weekdays,
            upcoming: snapshot.block.sessions.filter { $0.status == .planned && $0.date >= Calendar.current.startOfDay(for: .now) }
        )
        Task {
            let result = await environment.coach.interpretPlanEdit(request)
            guard let edit = result.value else {
                state = .message("Kesta can change machines, days, the long day, how long sessions are, move or swap a session, or skip days you're away. Try one of those.")
                return
            }
            switch store.preview(edit) {
            case .success(let preview):
                state = .idle
                text = ""
                pending = PendingPlanEdit(title: edit.title, result: preview, source: result.source)
            case .failure(let refusal):
                state = .message(refusal.message)
            }
        }
    }
}

// MARK: - The change, before it happens

/// The sessions an edit changes, before and after, with Apply and Cancel.
struct PlanChangeSheet: View {
    let pending: PendingPlanEdit
    let onApply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xLarge) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text(pending.title)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(KestaColor.ink)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let source = pending.source {
                            SourceBadge(source: source)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(pending.result.revision.changes.prefix(12).enumerated()), id: \.offset) { index, change in
                            if index > 0 { Hairline() }
                            ChangeRow(change: change)
                        }
                    }
                    if pending.result.revision.changes.count > 12 {
                        Text("And \(pending.result.revision.changes.count - 12) more later in the block.")
                            .font(.footnote)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .safeAreaBar(edge: .bottom) {
                Button("Change my plan") {
                    onApply()
                    dismiss()
                }
                .buttonStyle(.primary)
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.small)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .tint(KestaColor.ink)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(KestaColor.ground)
    }

    private var summary: LocalizedStringResource {
        let count = pending.result.revision.changes.count
        let past: LocalizedStringResource = "Finished sessions and your progress stay as they are."
        return count == 1 ? "One session changes. \(past)" : "\(count) sessions change. \(past)"
    }
}

private struct ChangeRow: View {
    let change: PlanChange
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the date sits above the sessions, so names keep the width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.medium))
        layout {
            Group {
                if typeSize.isAccessibilitySize {
                    Text(change.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(change.date, format: .dateTime.weekday(.abbreviated))
                        Text(change.date, format: .dateTime.day().month(.abbreviated))
                    }
                    .frame(width: 64, alignment: .leading)
                }
            }
            .font(.numeral(.subheadline))
            .foregroundStyle(KestaColor.inkMuted)
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                if let before = change.before {
                    side(before, faded: true, struck: change.after == nil || change.kind == .changed)
                }
                if let after = change.after {
                    side(after, faded: false, struck: false)
                } else {
                    Text("skipped")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    private func side(_ session: PlannedSession, faded: Bool, struck: Bool) -> some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: session.mode.symbol)
                .font(.footnote)
                .frame(width: 20)
                .accessibilityLabel(Text(session.mode.name))
            Text(SessionCopy.name(for: session))
                .font(faded ? .subheadline : .body)
                .strikethrough(struck)
            Spacer(minLength: Spacing.small)
            StructureStrip(structure: session.structure)
                .frame(width: 48, height: ShapeSize.week)
                .accessibilityHidden(true)
            Text("\(session.displayMinutes)′")
                .font(.numeral(.footnote))
                .frame(minWidth: 28, alignment: .trailing)
        }
        .foregroundStyle(faded ? KestaColor.inkMuted : KestaColor.ink)
        .opacity(faded ? 0.7 : 1)
    }
}

/// After a change: what changed, with Undo.
struct PlanUndoBar: View {
    let title: String
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: "checkmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityHidden(true)
            Text("Plan changed: \(title)")
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Spacing.small)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .frame(minHeight: HitTarget.standard)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(width: HitTarget.standard, height: HitTarget.standard)
            }
            .accessibilityLabel(Text("Dismiss"))
        }
        .padding(.leading, Spacing.large)
        .background(KestaColor.raised, in: .rect(cornerRadius: Radius.card))
    }
}

// MARK: - Edit setup

/// Machines, days, the long day and the longest session, as in onboarding. The rules rebuild the
/// plan from today and show the change before it's applied.
struct EditSetupView: View {
    let store: TrainingStore
    let onReview: (PendingPlanEdit) -> Void
    @State private var modes: Set<CardioMode> = []
    @State private var weekdays: Set<Int> = []
    @State private var daysPerWeek = 3
    @State private var longDay: Int?
    @State private var maxMinutes = 45
    @State private var message: LocalizedStringResource?
    @Environment(\.dismiss) private var dismiss
    private let lengths = [20, 30, 45, 60, 90]
    private let calendar = Calendar.current

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xLarge) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        SectionTitle("What you train on")
                        FlowRow(CardioMode.allCases) { mode in
                            ChoiceChip(title: mode.name, isSelected: modes.contains(mode), isNumeric: false) {
                                if modes.contains(mode) { modes.remove(mode) } else { modes.insert(mode) }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        SectionTitle("How many days a week")
                        CountStepper(label: "Training days a week", value: $daysPerWeek, range: 2...6, unit: "days a week")
                    }
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        SectionTitle("Which days are open")
                        WeekdayPicker(selection: $weekdays)
                    }
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        SectionTitle("Longest session that fits")
                        FlowRow(lengths) { minutes in
                            ChoiceChip(title: "\(minutes) min", isSelected: maxMinutes == minutes) { maxMinutes = minutes }
                        }
                    }
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        SectionTitle("Day with the most time")
                        let order = WeekdayPicker.weekOrder(calendar).filter(weekdays.contains)
                        FlowRow([0] + order) { weekday in
                            ChoiceChip(
                                title: weekday == 0 ? "Any" : "\(calendar.shortWeekdaySymbols[weekday - 1])",
                                isSelected: (longDay ?? 0) == weekday
                            ) { longDay = weekday == 0 ? nil : weekday }
                        }
                    }
                    if let message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(KestaColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .navigationTitle("Your training")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaBar(edge: .bottom) {
                Button("Review the changes", action: review)
                    .buttonStyle(.primary)
                    .disabled(modes.isEmpty || weekdays.count < daysPerWeek)
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .tint(KestaColor.ink)
            .onAppear(perform: load)
            .onChange(of: weekdays) { _, days in
                if let long = longDay, !days.contains(long) { longDay = nil }
            }
        }
        .presentationBackground(KestaColor.ground)
    }

    private func load() {
        guard let profile = store.snapshot?.profile else { return }
        modes = profile.modes
        weekdays = profile.availability.weekdays
        daysPerWeek = profile.availability.sessionsPerWeek ?? min(max(profile.current.sessionsPerWeek, 2), 6)
        longDay = profile.availability.longDay
        maxMinutes = profile.availability.maxSessionMinutes
    }

    private func review() {
        guard var profile = store.snapshot?.profile else { return }
        profile.modes = modes
        profile.availability = Availability(weekdays: weekdays, maxSessionMinutes: maxMinutes, sessionsPerWeek: daysPerWeek, longDay: longDay)
        switch store.preview(profile: profile) {
        case .success(let result):
            dismiss()
            onReview(PendingPlanEdit(title: String(localized: "New training setup"), result: result))
        case .failure(let refusal):
            message = refusal.message
        }
    }
}

// MARK: - Words

extension PlanEdit {
    /// A short title for the change: "Swimming added", "Away Mon 30 – Wed 2".
    var title: String {
        let day = Date.FormatStyle().weekday(.abbreviated).day()
        switch self {
        case .setMachines(let modes):
            return String(localized: "Train on \(ListFormatter.localizedString(byJoining: modes.sorted { $0.rawValue < $1.rawValue }.map { String(localized: $0.name) }))")
        case .setDays(let days):
            let names = WeekdayPicker.weekOrder(.current).filter(days.contains).map { Calendar.current.shortWeekdaySymbols[$0 - 1] }
            return String(localized: "Train on \(ListFormatter.localizedString(byJoining: names))")
        case .setDaysPerWeek(let count):
            return String(localized: "\(count) days a week")
        case .setLongDay(let weekday):
            return weekday.map { String(localized: "Long day \(Calendar.current.weekdaySymbols[$0 - 1])") } ?? String(localized: "No set long day")
        case .setLongestSession(let minutes):
            return String(localized: "Sessions up to \(minutes) min")
        case .swapMachine(let date, let mode):
            return String(localized: "\(date.formatted(day)) on the \(String(localized: mode.name).lowercased())")
        case .move(let from, let to):
            return String(localized: "Move \(from.formatted(day)) to \(to.formatted(day))")
        case .place(let session, let date):
            return String(localized: "\(String(localized: SessionCopy.name(for: session))) on \(date.formatted(day))")
        case .away(let from, let through, let free):
            let away = Calendar.current.isDate(from, inSameDayAs: through)
                ? String(localized: "Away \(from.formatted(day))")
                : String(localized: "Away \(from.formatted(day)) – \(through.formatted(day))")
            guard !free.isEmpty else { return away }
            let days = ListFormatter.localizedString(byJoining: free.sorted().map { $0.formatted(.dateTime.weekday(.wide)) })
            return String(localized: "\(away), training \(days)")
        case .skip(let from, let through):
            return Calendar.current.isDate(from, inSameDayAs: through)
                ? String(localized: "Away \(from.formatted(day))")
                : String(localized: "Away \(from.formatted(day)) – \(through.formatted(day))")
        }
    }
}

extension PlanEditRefusal {
    var message: LocalizedStringResource {
        switch self {
        case .noSessionThatDay: "There's no session planned that day."
        case .inThePast: "That day has passed. Changes apply from today."
        case .outsideTheBlock: "That's outside this block."
        case .dayTaken: "There's already a session that day."
        case .hardDaysTooClose: "That would put two hard sessions on back-to-back days. Pick a day further from the other hard session."
        case .machineNotForIntervals: "Hard intervals need a machine you can push on. Swimming and walking stay for easy sessions."
        case .machineNotForTest: "This fitness test needs a machine its protocol allows."
        case .noMachines: "Keep at least one machine."
        case .noDays: "Keep at least one day open."
        case .tooShort(let minimum): "Sessions need at least \(minimum) minutes."
        case .nothingToChange: "Your plan already fits that."
        case .wouldReplaceTest: "That day has a fitness test. Pick another day."
        case .tooCloseToTest: "Hard work right after a fitness test doesn't leave time to recover. Pick a day further from the test."
        }
    }
}
