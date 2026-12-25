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

// MARK: - The change, before it happens

/// The sessions an edit changes, before and after, with Apply and Cancel. If the plan moves on
/// while the sheet is open, it shows what the edit would do now, or why it no longer can.
struct PlanChangeSheet: View {
    let pending: PendingPlanEdit
    let onApply: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    /// What was on screen when the athlete confirmed, held while the sheet closes.
    @State private var confirmed: PlanEditResult?

    var body: some View {
        switch current {
        case .success(let result): sheet(result)
        case .failure(let refusal): sheet(nil, refusal: refusal)
        }
    }

    private var current: Result<PlanEditResult, PlanEditRefusal> {
        if let confirmed { return .success(confirmed) }
        return environment?.training.refreshed(pending.result) ?? .success(pending.result)
    }

    private func sheet(_ result: PlanEditResult?, refusal: PlanEditRefusal? = nil) -> some View {
        let changes = result?.revision.changes ?? []
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xLarge) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text(pending.title)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(KestaColor.ink)
                        Text(summary(changes.count, refusal: refusal))
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let source = pending.source {
                            SourceBadge(source: source)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(changes.prefix(12).enumerated()), id: \.offset) { index, change in
                            if index > 0 { Hairline() }
                            ChangeRow(change: change, in: changes)
                        }
                    }
                    if changes.count > 12 {
                        Text("And \(changes.count - 12) more later in the block.")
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
                if let result {
                    Button("Change my plan") {
                        confirmed = result
                        onApply()
                        dismiss()
                    }
                    .buttonStyle(.primary)
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
                }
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

    private func summary(_ count: Int, refusal: PlanEditRefusal?) -> LocalizedStringResource {
        if let refusal { return "Your plan has changed since. \(refusal.message)" }
        let past: LocalizedStringResource = "Finished sessions and your progress stay as they are."
        return count == 1 ? "One session changes. \(past)" : "\(count) sessions change. \(past)"
    }
}

/// One changed session: the day, the session before (struck through when it changes or goes)
/// and after, or "skipped".
struct ChangeRow: View {
    let date: Date
    let before: PlannedSession?
    let after: PlannedSession?
    /// The same session reshaped, rather than one swapped for another.
    let isChanged: Bool
    /// Where a session that leaves this day went, when it moved rather than being skipped.
    let movedTo: Date?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(change: PlanChange, in changes: [PlanChange]) {
        date = change.date
        before = change.before
        after = change.after
        isChanged = change.kind == .changed
        movedTo = Self.movedTo(change.before, leaving: change.date, afters: changes.map { ($0.date, $0.after) }, removed: change.after == nil)
    }

    init(line: ChangeLine, in lines: [ChangeLine]) {
        date = line.date
        before = line.before
        after = line.after
        isChanged = line.kind == .changed
        movedTo = Self.movedTo(line.before, leaving: line.date, afters: lines.map { ($0.date, $0.after) }, removed: line.after == nil)
    }

    /// The day the same session lands on elsewhere in the change, if it does.
    private static func movedTo(_ before: PlannedSession?, leaving day: Date, afters: [(Date, PlannedSession?)], removed: Bool) -> Date? {
        guard removed, let id = before?.id else { return nil }
        return afters.first { $0.1?.id == id && !Calendar.current.isDate($0.0, inSameDayAs: day) }?.0
    }

    var body: some View {
        // At accessibility sizes the date sits above the sessions, so names keep the width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.medium))
        layout {
            Group {
                if typeSize.isAccessibilitySize {
                    Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(date, format: .dateTime.weekday(.abbreviated))
                        Text(date, format: .dateTime.day().month(.abbreviated))
                    }
                    .frame(width: 64, alignment: .leading)
                }
            }
            .font(.numeral(.subheadline))
            .foregroundStyle(KestaColor.inkMuted)
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                if let before {
                    side(before, faded: true, struck: after == nil || isChanged)
                }
                if let after {
                    side(after, faded: false, struck: false)
                } else if let movedTo {
                    Text("moved to \(movedTo, format: .dateTime.weekday(.abbreviated).day())")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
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
        .padding(.vertical, Spacing.xSmall)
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
