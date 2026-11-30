import SwiftUI
import TrainingKit

/// The whole block: where your fitness is going, the block as a score of session shapes, and
/// every week's sessions.
struct PlanView: View {
    let store: TrainingStore
    @Namespace private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var pending: PendingPlanEdit?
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
        launcher.running = SessionLaunch(session: session)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let snapshot = store.snapshot {
                        let block = snapshot.block
                        let current = TodayView.week(containing: .now, in: block)?.index ?? 0
                        VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                            BlockScore(block: block, currentWeek: current) { week in
                                withAnimation(reduceMotion ? nil : .kesta) { proxy.scrollTo(week, anchor: .top) }
                            }

                            if let edit = store.lastEdit {
                                PlanUndoBar(title: edit.title) {
                                    withAnimation(reduceMotion ? nil : .kesta) { store.undoLastEdit() }
                                } onDismiss: {
                                    withAnimation(reduceMotion ? nil : .kestaFade) { store.dismissLastEdit() }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            // Spacing goes after each week: a stack's spacing would also part a header from its rows.
                            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                ForEach(block.weeks) { week in
                                    Section {
                                        VStack(spacing: 0) {
                                            ForEach(Array(week.sessions.enumerated()), id: \.element.id) { index, session in
                                                if index > 0 { Hairline() }
                                                NavigationLink(value: session) { SessionRow(session: session) }
                                                    .buttonStyle(.plain)
                                                    .zoomSource(session.id, in: zoom)
                                                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                                                        // Rows settle in as they scroll onto the page.
                                                        content.opacity(reduceMotion || phase.isIdentity ? 1 : 0.35)
                                                    }
                                            }
                                        }
                                        .padding(.bottom, Spacing.xxLarge)
                                    } header: {
                                        WeekHeader(week: week, isCurrent: week.index == current)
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
                    .lineLimit(1)
                Image(systemName: "mic.fill")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.leading, Spacing.small)
            .padding(.trailing, Spacing.large)
            .frame(minHeight: HitTarget.standard)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityHint(Text("Opens the Coach tab, ready to type or talk"))
    }
}

/// The block at a glance: one line per week, a tiny shape on each training day, like a score.
/// Tapping a week scrolls to its sessions.
private struct BlockScore: View {
    let block: TrainingBlock
    let currentWeek: Int
    let select: (Int) -> Void

    var body: some View {
        let done = block.sessions.filter { $0.status == .completed }.count
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("Week \(currentWeek + 1) of \(block.weeks.count)")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("\(String(localized: block.weeks[safe: currentWeek]?.phase.name ?? "")) phase · \(done) of \(block.sessions.count) sessions done")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            }
            VStack(spacing: Spacing.xxSmall) {
                ForEach(block.weeks) { week in
                    Button {
                        select(week.index)
                    } label: {
                        ScoreLine(week: week, start: weekStart(week.index), isCurrent: week.index == currentWeek)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Week \(week.index + 1), \(Text(week.phase.name)), \(week.sessions.count) sessions\(week.index == currentWeek ? Text(", this week") : Text(verbatim: ""))"))
                    .accessibilityHint(Text("Shows this week's sessions"))
                }
            }
        }
    }

    private func weekStart(_ index: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: index * 7, to: block.startDate) ?? block.startDate
    }
}

private struct ScoreLine: View {
    let week: PlanWeek
    let start: Date
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.small) {
            Text("w\(week.index + 1)")
                .font(.numeral(.caption, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? KestaColor.ink : KestaColor.inkMuted)
                .frame(minWidth: 28, alignment: .leading)
            HStack(alignment: .bottom, spacing: Spacing.xSmall) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = Calendar.current.date(byAdding: .day, value: offset, to: start) ?? start
                    let session = week.sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(KestaColor.hairline).frame(height: 1)
                        if let session {
                            StructureStrip(structure: session.structure)
                                .opacity(session.status == .planned ? 1 : (session.status == .completed ? 0.45 : 0.2))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                }
            }
        }
        .padding(.vertical, Spacing.small)
        .padding(.horizontal, Spacing.small)
        .frame(minHeight: 36)
        .background(isCurrent ? KestaColor.surface : .clear, in: .rect(cornerRadius: Radius.small))
        .contentShape(.rect)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private struct WeekHeader: View {
    let week: PlanWeek
    let isCurrent: Bool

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
