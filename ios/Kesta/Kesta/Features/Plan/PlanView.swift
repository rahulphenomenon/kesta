import SwiftUI
import TrainingKit

/// The whole block, this week first: its sessions, then the block as a score of session shapes,
/// then the weeks ahead and the ones behind.
struct PlanView: View {
    let store: TrainingStore
    @Namespace private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var pending: PendingPlanEdit?
    /// Moves at midnight, so this week and what's missed stay true while the tab is open.
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var editingSetup = false
    @State private var showingWorkouts = false
    /// A workout to start once the workouts sheet has closed.
    @State private var pendingStart: PlannedSession?
    @Environment(SessionLauncher.self) private var launcher
    @Environment(\.talkToCoach) private var talkToCoach

    /// Starts the workout chosen in the workouts sheet, once the sheet is gone.
    private func startPending() {
        guard let session = pendingStart else { return }
        pendingStart = nil
        launcher.start(session)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let snapshot = store.snapshot {
                        let block = snapshot.block
                        let current = block.weekIndex(containing: today)
                        VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                            PlanTitle(block: block, currentWeek: current)

                            if let edit = store.lastEdit {
                                PlanUndoBar(title: edit.title) {
                                    withAnimation(reduceMotion ? nil : .kesta) { store.undoLastEdit() }
                                } onDismiss: {
                                    withAnimation(reduceMotion ? nil : .kestaFade) { store.dismissLastEdit() }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            if let week = block.weeks[safe: current] {
                                VStack(alignment: .leading, spacing: 0) {
                                    WeekHeader(week: week, isCurrent: true)
                                    rows(of: week)
                                }
                                .id(week.index)
                            }

                            BlockScore(block: block, currentWeek: current, today: today) { week in
                                withAnimation(reduceMotion ? nil : .kesta) { proxy.scrollTo(week, anchor: .top) }
                            }

                            // Spacing goes after each week: a stack's spacing would also part a header from its rows.
                            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                ForEach(block.weeks.filter { $0.index > current } + block.weeks.filter { $0.index < current }) { week in
                                    Section {
                                        rows(of: week)
                                            .padding(.bottom, Spacing.xxLarge)
                                    } header: {
                                        WeekHeader(week: week, isCurrent: false, isPast: week.index < current)
                                    }
                                    .id(week.index)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.page)
                        .padding(.top, Spacing.small)
                        .padding(.bottom, Spacing.huge)
                    }
                }
                .background(KestaColor.ground)
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .safeAreaBar(edge: .bottom) {
                    AskKaiCapsule(action: talkToCoach.compose)
                        .padding(.bottom, Spacing.small)
                }
                .animation(reduceMotion ? nil : .kesta, value: store.snapshot?.block.revision)
                .currentDay($today)
                .sheet(item: $pending) { pending in
                    PlanChangeSheet(pending: pending) {
                        withAnimation(reduceMotion ? nil : .kesta) { store.apply(pending.result, title: pending.title) }
                    }
                }
                .sheet(isPresented: $editingSetup) {
                    EditSetupView(store: store) { review in
                        // The setup sheet closes first; the change opens once it has gone.
                        Task {
                            try? await Task.sleep(for: .milliseconds(450))
                            pending = review
                        }
                    }
                }
                .sheet(isPresented: $showingWorkouts, onDismiss: startPending) {
                    WorkoutsView(store: store) { session in
                        pendingStart = session
                        showingWorkouts = false
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Plan options", systemImage: "slider.horizontal.3") {
                            Button("Machines, days and session length", systemImage: "figure.indoor.cycle") { editingSetup = true }
                            Button("Workouts", systemImage: "plus") { showingWorkouts = true }
                        }
                    }
                }
                .navigationTitle("Plan")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: PlannedSession.self) { session in
                    Group {
                        if let completed = store.completed(for: session.id) {
                            CompletedSessionView(completed: completed)
                        } else if let glasses = environment.lens.session(finishing: session.id) {
                            GlassesSessionDetail(planned: session, session: glasses)
                        } else {
                            SessionDetailView(session: session, store: store)
                        }
                    }
                    .zoomDestination(session.id, in: zoom)
                }
                .tint(KestaColor.ink)
            }
        }
    }

    private func rows(of week: PlanWeek) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(week.sessions.enumerated()), id: \.element.id) { index, session in
                if index > 0 { Hairline() }
                NavigationLink(value: session) { SessionRow(session: session, today: today) }
                    .buttonStyle(.plain)
                    .zoomSource(session.id, in: zoom)
                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                        // Rows settle in as they scroll onto the page.
                        content.opacity(reduceMotion || phase.isIdentity ? 1 : 0.35)
                    }
            }
        }
    }
}

/// One glass capsule over the tab bar: change the plan by asking Kai.
private struct AskKaiCapsule: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.small) {
                CoachAvatar(size: 26)
                Text("Ask Kai to change your plan")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "mic.fill")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.leading, Spacing.small)
            .padding(.trailing, Spacing.large)
            .padding(.vertical, Spacing.xSmall)
            .frame(minHeight: HitTarget.standard)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityHint(Text("Opens the Coach tab, ready to type or talk"))
    }
}

/// Where the athlete is in the block, in one line and one count.
private struct PlanTitle: View {
    let block: TrainingBlock
    let currentWeek: Int

    var body: some View {
        let done = block.sessions.filter { $0.status == .completed }.count
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text("Week \(currentWeek + 1) of \(block.weeks.count)")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            if let phase = block.weeks[safe: currentWeek]?.phase {
                Text("\(String(localized: phase.name)) phase · \(done) of \(block.sessions.count) sessions done")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The block at a glance: one line per week, a tiny shape on each training day, like a score.
/// The columns are the plan week's days, which start on the block's first day. Tapping a week
/// scrolls to its sessions.
private struct BlockScore: View {
    let block: TrainingBlock
    let currentWeek: Int
    let today: Date
    let select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            GroupLabel("the block")
            VStack(spacing: Spacing.xxSmall) {
                ScoreColumns {
                    Color.clear.frame(height: 1)
                } day: { offset in
                    Text(weekdayLetter(offset))
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                .padding(.horizontal, Spacing.small)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)

                ForEach(block.weeks) { week in
                    Button {
                        select(week.index)
                    } label: {
                        ScoreLine(week: week, days: block.days(inWeek: week.index), isCurrent: week.index == currentWeek, today: today)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(week.index == currentWeek
                        ? Text("Week \(week.index + 1), \(Text(week.phase.name)), this week")
                        : Text("Week \(week.index + 1), \(Text(week.phase.name))"))
                    .accessibilityValue(Text(spoken(week)))
                    .accessibilityHint(Text("Shows this week's sessions"))
                }
            }
            legend
        }
    }

    /// The marks in words, for the ones in use.
    private var legend: some View {
        let states = Set(block.sessions.map { $0.state(on: today) })
        return FlowRow([PlannedSessionState.done, .missed, .skipped, .today].filter(states.contains)) { state in
            HStack(spacing: Spacing.xSmall) {
                ScoreMark(state: state)
                Text(legendWord(state))
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .padding(.trailing, Spacing.small)
        }
        .padding(.horizontal, Spacing.small)
        .accessibilityHidden(true)
    }

    private func legendWord(_ state: PlannedSessionState) -> LocalizedStringResource {
        switch state {
        case .done: "done"
        case .missed: "missed"
        case .skipped: "skipped"
        case .today: "today"
        case .upcoming: "ahead"
        }
    }

    private func weekdayLetter(_ offset: Int) -> String {
        let calendar = Calendar.current
        let first = calendar.component(.weekday, from: block.startDate) - 1
        return calendar.veryShortWeekdaySymbols[(first + offset) % 7]
    }

    private func spoken(_ week: PlanWeek) -> String {
        let states = week.sessions.map { $0.state(on: today) }
        let done = states.filter { $0 == .done }.count
        let missed = states.filter { $0 == .missed }.count
        var parts = [String(localized: "\(week.sessions.count) sessions")]
        if done > 0 { parts.append(String(localized: "\(done) done")) }
        if missed > 0 { parts.append(String(localized: "\(missed) missed")) }
        if states.contains(.today) { parts.append(String(localized: "one today")) }
        return parts.formatted(.list(type: .and, width: .narrow))
    }
}

/// The score's columns, shared by the weekday letters and every week, so they line up.
private struct ScoreColumns<Leading: View, Day: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let day: (Int) -> Day
    @ScaledMetric(relativeTo: .caption) private var leadingWidth: CGFloat = 28

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.small) {
            leading.frame(width: leadingWidth, alignment: .leading)
            HStack(alignment: .bottom, spacing: Spacing.xSmall) {
                ForEach(0..<7, id: \.self) { offset in
                    day(offset).frame(maxWidth: .infinity)
                }
            }
        }
    }
}

private struct ScoreLine: View {
    let week: PlanWeek
    let days: [Date]
    let isCurrent: Bool
    let today: Date

    var body: some View {
        ScoreColumns {
            Text("w\(week.index + 1)")
                .font(.numeral(.caption, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
        } day: { offset in
            let session = days[safe: offset].flatMap { day in
                week.sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
            }
            let state = session?.state(on: today)
            VStack(spacing: Spacing.xSmall) {
                ZStack(alignment: .bottom) {
                    Rectangle().fill(KestaColor.hairline).frame(height: 1)
                    if let session, let state {
                        StructureStrip(structure: session.structure)
                            .opacity(state == .missed || state == .skipped ? 0.25 : 1)
                    }
                }
                .frame(height: 20)
                ScoreMark(state: state ?? .upcoming)
            }
        }
        .padding(.vertical, Spacing.xSmall)
        .padding(.horizontal, Spacing.small)
        .frame(minHeight: HitTarget.standard)
        .background(isCurrent ? KestaColor.surface : .clear, in: .rect(cornerRadius: Radius.small))
        .contentShape(.rect)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// What became of a session, as a glyph under its shape: never by shade alone.
private struct ScoreMark: View {
    let state: PlannedSessionState

    var body: some View {
        Group {
            switch state {
            case .done: Image(systemName: "checkmark").foregroundStyle(KestaColor.ink)
            case .missed: Image(systemName: "xmark").foregroundStyle(KestaColor.inkMuted)
            case .skipped: Image(systemName: "minus").foregroundStyle(KestaColor.inkMuted)
            case .today: Image(systemName: "circle.fill").foregroundStyle(KestaColor.signal)
            case .upcoming: Color.clear
            }
        }
        .font(.system(size: 8, weight: .bold))
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
    }
}

private struct WeekHeader: View {
    let week: PlanWeek
    let isCurrent: Bool
    var isPast = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text("Week \(week.index + 1)")
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
            Text(String(localized: week.isLighter ? "\(String(localized: week.phase.name).lowercased()), lighter" : "\(String(localized: week.phase.name).lowercased())"))
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
            Spacer(minLength: Spacing.small)
            if isCurrent {
                Text("this week")
                    .font(.unit)
                    .foregroundStyle(KestaColor.ink)
            } else if isPast {
                Text("earlier")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .padding(.top, Spacing.medium)
        .padding(.bottom, Spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.ground)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension Phase {
    var name: LocalizedStringResource {
        switch self {
        case .base: "Base"
        case .build: "Build"
        case .peak: "Peak"
        }
    }
}
