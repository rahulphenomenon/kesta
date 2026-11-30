import SessionKit
import SwiftUI
import TrainingKit

/// The daily screen: the week as seven small shapes, and the selected day's session drawn large.
struct TodayView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var showingSettings = false
    @State private var showingWorkouts = false
    /// A workout to start once the workouts sheet has closed.
    @State private var pendingStart: PlannedSession?
    @Namespace private var zoom
    @Environment(SessionLauncher.self) private var launcher
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.talkToCoach) private var talkToCoach

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    content(snapshot)
                }
            }
            .background(KestaColor.ground)
            .navigationTitle(Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)))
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
            .navigationDestination(for: ReceiptLink.self) { link in
                if let completed = store.snapshot?.sessions.first(where: { $0.id == link.id }) {
                    CompletedSessionView(completed: completed)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Workouts", systemImage: "plus") { showingWorkouts = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .safeAreaBar(edge: .bottom) {
                // A missed session is never made up later (docs/TRAINING.md §4), so only today's starts.
                if let session = startable {
                    StartSessionButton(session: session, store: store)
                        .padding(.horizontal, Spacing.page)
                        .padding(.bottom, Spacing.small)
                }
            }
            .tint(KestaColor.ink)
            .sheet(isPresented: $showingSettings) {
                SettingsView(store: store, systemCheck: systemCheck)
            }
            .sheet(isPresented: $showingWorkouts, onDismiss: startPending) {
                WorkoutsView(store: store) { session in
                    pendingStart = session
                    showingWorkouts = false
                }
            }
        }
    }

    /// Starts the workout chosen in the workouts sheet, once the sheet is gone.
    private func startPending() {
        guard let session = pendingStart else { return }
        pendingStart = nil
        launcher.running = SessionLaunch(session: session)
    }

    private func content(_ snapshot: TrainingStore.Snapshot) -> some View {
        let block = snapshot.block
        let today = Calendar.current.startOfDay(for: .now)
        let session = block.sessions.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
        let next = block.sessions.first { $0.date > selectedDay && $0.status == .planned }
        // On a rest day the next session is drawn above, so the list starts after it.
        // Workouts that day outside the plan: built, quick, or a session from another block.
        let planned = Set(block.sessions.map(\.id))
        let extras = snapshot.sessions.filter {
            Calendar.current.isDate($0.record.startedAt, inSameDayAs: selectedDay) && !($0.record.plannedSessionID.map { planned.contains($0) } ?? false)
        }
        // On a day with no planned session, the first workout done that day is the day's hero.
        let doneInstead = session == nil ? extras.first : nil
        let extra = extras.filter { $0.id != doneInstead?.id }
        let upcoming = block.sessions.filter { $0.status == .planned && $0.date > max(selectedDay, today) && (session != nil || $0.id != next?.id) }.prefix(3)
        let doneDays = Set(snapshot.sessions.map { Calendar.current.startOfDay(for: $0.record.startedAt) })
        return VStack(alignment: .leading, spacing: Spacing.xxLarge) {
            WeekStrip(days: Self.calendarWeek(containing: .now), sessions: block.sessions, doneDays: doneDays, selection: $selectedDay)

            if Calendar.current.isDateInToday(selectedDay), let line = KaiLines.today(snapshot: snapshot, lastEdit: store.lastEdit) {
                KaiNote(line: line, action: talkToCoach.callAsFunction)
                    .transition(.opacity)
            }

            if case .conflict(let remote) = environment.planSync.state {
                TwoPlansCard(local: block, remote: remote)
                    .transition(.opacity)
            }

            if let interrupted = environment.interruptedSession {
                InterruptedSessionCard(journal: interrupted)
                    .transition(.opacity)
            }

            Group {
                if let session {
                    if session.status == .completed {
                        DoneSummary(session: session, completed: store.completed(for: session.id), glasses: environment.lens.session(finishing: session.id), testResult: Self.testResult(for: session, in: store), zoom: zoom)
                    } else {
                        SessionHero(session: session, store: store, missed: session.status == .planned && session.date < today, zoom: zoom)
                    }
                } else if let doneInstead {
                    DoneForToday(done: doneInstead, block: block, next: next, zoom: zoom)
                } else {
                    RestDay(day: selectedDay, next: next, blockEnd: block.endDate, zoom: zoom) { showingWorkouts = true }
                }
            }
            // Planned days share one hero, so its shape morphs and its minutes count from one
            // session to the next; a change of kind crossfades.
            .id(session.map { $0.status == .completed ? "done" : "planned" } ?? (doneInstead == nil ? "rest" : "done-extra"))
            .transition(.opacity)

            // Workouts from the glasses that day, other than the one the receipt above shows.
            let glasses = environment.lens.sessions.filter {
                Calendar.current.isDate($0.finishedAt, inSameDayAs: selectedDay) && ($0.plannedSessionID == nil || $0.plannedSessionID != session?.id)
            }
            if !glasses.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("on your glasses")
                    VStack(spacing: 0) {
                        ForEach(Array(glasses.enumerated()), id: \.element.id) { index, workout in
                            if index > 0 { Hairline() }
                            GlassesSessionRow(session: workout)
                        }
                    }
                }
                .transition(.opacity)
            }

            if !extra.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("outside the plan")
                    VStack(spacing: 0) {
                        ForEach(Array(extra.enumerated()), id: \.element.id) { index, done in
                            if index > 0 { Hairline() }
                            NavigationLink(value: ReceiptLink(id: done.id)) {
                                SessionRow(session: ProgressModel.planned(for: done, in: block))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transition(.opacity)
            }

            if let adjustment = snapshot.lastAdjustment, let line = adjustment.summary,
               adjustment.sessionDate >= today {
                PlanChangeNote(line: line, rating: adjustment.rating)
            }

            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("coming up")
                    VStack(spacing: 0) {
                        ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, session in
                            if index > 0 { Hairline() }
                            NavigationLink(value: session) { SessionRow(session: session) }
                                .buttonStyle(.plain)
                                .zoomSource(session.id, in: zoom)
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.huge)
        .animation(reduceMotion ? nil : .kesta, value: selectedDay)
    }


    /// The session the bottom bar starts: the selected day's, when it is today and still to do.
    private var startable: PlannedSession? {
        guard environment.interruptedSession == nil,
              Calendar.current.isDateInToday(selectedDay),
              let session = store.snapshot?.block.sessions.first(where: { Calendar.current.isDateInToday($0.date) }),
              session.status == .planned
        else { return nil }
        return session
    }

    /// The plan week containing `day`, or the nearest one.
    static func week(containing day: Date, in block: TrainingBlock) -> PlanWeek? {
        let calendar = Calendar.current
        let offset = calendar.dateComponents([.day], from: block.startDate, to: calendar.startOfDay(for: day)).day ?? 0
        let index = min(max(offset / 7, 0), block.weeks.count - 1)
        return block.weeks.indices.contains(index) ? block.weeks[index] : nil
    }

    /// The seven days of the calendar week containing `date`, starting on the locale's first
    /// weekday.
    /// The VO2 max a fitness test gave, measured the day it was done.
    static func testResult(for session: PlannedSession, in store: TrainingStore) -> FitnessEstimate? {
        guard let test = session.benchmark, let done = store.completed(for: session.id)?.record.endedAt else { return nil }
        return store.snapshot?.fitnessHistory?.last {
            $0.source == .benchmark(test) && Calendar.current.isDate($0.measuredAt, inSameDayAs: done)
        }
    }

    static func calendarWeek(containing date: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }
}

// MARK: - Week strip

/// Seven days, each with a tiny shape of its session. Rest days stay empty; today's date is in
/// the signal colour; the selected day sits on a raised tile.
private struct WeekStrip: View {
    let days: [Date]
    let sessions: [PlannedSession]
    /// Days with a finished workout, planned or not.
    let doneDays: Set<Date>
    @Binding var selection: Date
    @Namespace private var tile

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            ForEach(days, id: \.self) { day in
                let session = sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                let isSelected = Calendar.current.isDate(day, inSameDayAs: selection)
                let isToday = Calendar.current.isDateInToday(day)
                Button {
                    selection = Calendar.current.startOfDay(for: day)
                } label: {
                    VStack(spacing: Spacing.small) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.numeral(.caption))
                            .foregroundStyle(KestaColor.inkMuted)
                        Text(day, format: .dateTime.day())
                            .font(.numeral(.body, weight: isToday ? .semibold : .regular))
                            .foregroundStyle(isToday ? KestaColor.signal : KestaColor.ink)
                        DayShape(session: session, done: doneDays.contains(Calendar.current.startOfDay(for: day)) || session?.status == .completed)
                            .frame(height: 14)
                            .padding(.horizontal, Spacing.xSmall)
                    }
                    .padding(.vertical, Spacing.small)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .fill(KestaColor.raised)
                                .matchedGeometryEffect(id: "selection", in: tile)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: isSelected)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(day: day, session: session, isToday: isToday))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        // Seven cells must fit one row, so the strip caps its text like navigation chrome.
        // Each cell's spoken label carries the full date and session.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func accessibilityLabel(day: Date, session: PlannedSession?, isToday: Bool) -> Text {
        let date = Text(day, format: .dateTime.weekday(.wide).day().month(.wide))
        let prefix = isToday ? Text("Today, \(date)") : date
        guard let session else {
            return doneDays.contains(Calendar.current.startOfDay(for: day)) ? Text("\(prefix), workout done") : Text("\(prefix), rest day")
        }
        let status: Text = switch session.status {
        case .completed: Text(", done")
        case .skipped: Text(", skipped")
        case .planned: Text(verbatim: "")
        }
        return Text("\(prefix), \(Text(SessionCopy.name(for: session))), \(session.displayMinutes) minutes\(status)")
    }
}

/// A day's session as a tiny shape: full grey to come, faded when done, faint when skipped.
private struct DayShape: View {
    let session: PlannedSession?
    /// A workout was finished that day: a check sits over the faded shape.
    var done = false

    var body: some View {
        ZStack {
            if let session {
                StructureStrip(structure: session.structure)
                    .opacity(done ? 0.25 : (session.status == .planned ? 1 : 0.2))
            }
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(KestaColor.ink)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The day's session

/// A planned session, drawn large: its shape, its minutes, its parts, and for a fitness test,
/// the test to do.
private struct SessionHero: View {
    let session: PlannedSession
    let store: TrainingStore
    /// A day that has passed without the session. It's never made up later (TRAINING.md §4).
    var missed = false
    let zoom: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SessionKicker(session: session)
                Text(SessionCopy.name(for: session))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(missed ? KestaColor.inkMuted : KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if missed {
                    Text("Missed. The plan carries on from today without making it up.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: Spacing.medium) {
                MorphingShape(structure: session.structure)
                    // A session of a few long steps reads as slabs when drawn tall.
                    .frame(height: session.structure.steps.count <= 3 ? 64 : 120)
                MinutesAndPeak(minutes: session.displayMinutes, peak: session.structure.peakEffort)
            }

            if let test = session.benchmark {
                Text(test.instructions)
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                StepBreakdown(structure: session.structure)
            }

            NavigationLink(value: session) {
                HStack {
                    Text(session.benchmark != nil ? "How it runs, or change the test" : "Every step, and how it should feel")
                        .font(.body)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(KestaColor.ink)
                .frame(minHeight: HitTarget.standard)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .zoomSource(session.id, in: zoom)
        }
    }
}

/// A session already done, as a short receipt with the shape you ran. Its record may be missing
/// if it was finished on another iPhone before history synced.
private struct DoneSummary: View {
    let session: PlannedSession
    let completed: CompletedSession?
    /// The workout from the glasses that finished it, when it was done there.
    let glasses: GlassesSession?
    /// For a fitness test: the VO2 max it gave, once the result was saved.
    let testResult: FitnessEstimate?
    let zoom: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SessionKicker(session: session)
                Text(SessionCopy.name(for: session))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let record = completed?.record {
                NavigationLink(value: session) {
                    receipt(record)
                }
                .buttonStyle(ReceiptPress())
                .zoomSource(session.id, in: zoom)
                .accessibilityHint(Text("Opens the full receipt"))
            } else if let glasses {
                GlassesReceipt(session: glasses, planned: session.structure)
            } else {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    StructureStrip(structure: session.structure)
                        .frame(height: 64)
                        .opacity(0.45)
                    Text("Done. The details are on the iPhone you trained with.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func receipt(_ record: SessionRecord) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.endedEarly ? "ended early" : "done")
                Spacer()
                Text(record.endedAt, format: .dateTime.hour().minute())
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)

            StructureStrip(steps: record.steps.map { SessionStep($0.role, .time(seconds: max($0.actualSeconds, 1)), $0.effort) }, current: nil, currentProgress: 0)
                .frame(height: 48)
                .accessibilityHidden(true)

            PerforatedRule()
            VStack(spacing: Spacing.small) {
                if let testResult {
                    line("vo2 max", testResult.vo2Max.formatted(.number.precision(.fractionLength(1))))
                }
                line("time", Duration.seconds(record.activeSeconds).formatted(.time(pattern: .minuteSecond)))
                if record.plannedWorkReps > 1 {
                    line("reps", "\(record.completedWorkReps)/\(record.plannedWorkReps)")
                }
                if let average = record.averageWorkHeartRate {
                    line(record.heartRateUnit, "\(average)")
                }
                if let rating = record.rating {
                    line("felt", String(localized: rating.name).lowercased())
                }
            }
            PerforatedRule()
            HStack {
                Text("See the receipt")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(KestaColor.ink)
            .frame(minHeight: HitTarget.standard)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.large)
        .padding(.bottom, Spacing.small + Spacing.small)
        .background(KestaColor.surface, in: ReceiptPaper.receipt)
        .contentShape(ReceiptPaper.receipt)
    }

    private func line(_ label: LocalizedStringResource, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(KestaColor.inkMuted)
            Spacer(minLength: Spacing.small)
            Text(value)
                .foregroundStyle(KestaColor.ink)
        }
        .font(.numeral(.subheadline))
        .accessibilityElement(children: .combine)
    }
}

/// Kai's one line about today, from real state. Taps through to the Coach tab.
private struct KaiNote: View {
    let line: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: Spacing.small) {
                CoachAvatar(size: 30)
                ChatBubble(line, side: .coach)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.large)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Coach Kai: \(line)"))
        .accessibilityHint(Text("Opens the Coach tab"))
    }
}

/// A day with no planned session but a workout done: what was done, and what's next. No
/// "Train anyway": the day's training is in.
private struct DoneForToday: View {
    let done: CompletedSession
    let block: TrainingBlock
    let next: PlannedSession?
    let zoom: Namespace.ID

    var body: some View {
        let record = done.record
        let planned = ProgressModel.planned(for: done, in: block)
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                HStack(spacing: Spacing.small) {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityHidden(true)
                    Text("Done for today")
                }
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: planned))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }

            NavigationLink(value: ReceiptLink(id: done.id)) {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    StructureStrip(steps: record.steps.map { SessionStep($0.role, .time(seconds: max($0.actualSeconds, 1)), $0.effort) }, current: nil, currentProgress: 0)
                        .frame(height: 56)
                        .accessibilityHidden(true)
                    HStack(alignment: .lastTextBaseline) {
                        BigFigure(value: "\(max(Int((Double(record.activeSeconds) / 60).rounded()), 1))", unit: "min")
                        Spacer(minLength: Spacing.small)
                        VStack(alignment: .trailing, spacing: Spacing.xxSmall) {
                            Text(record.rating.map { String(localized: $0.name).lowercased() } ?? String(localized: "not rated"))
                                .font(.numeral(.title3))
                                .foregroundStyle(KestaColor.ink)
                            Text("felt")
                                .font(.unit)
                                .foregroundStyle(KestaColor.inkMuted)
                        }
                    }
                    HStack {
                        Text("See the receipt")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(KestaColor.ink)
                    .frame(minHeight: HitTarget.standard)
                }
                .padding(.horizontal, Spacing.large)
                .padding(.top, Spacing.large)
                .padding(.bottom, Spacing.small)
                .background(KestaColor.surface, in: ReceiptPaper.receipt)
                .contentShape(ReceiptPaper.receipt)
            }
            .buttonStyle(ReceiptPress())

            if let next {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("next")
                    NavigationLink(value: next) { SessionRow(session: next) }
                        .buttonStyle(.plain)
                        .zoomSource(next.id, in: zoom)
                }
            }
        }
    }
}

/// A day without a session: why rest matters, and what's next.
private struct RestDay: View {
    let day: Date
    let next: PlannedSession?
    /// The block's last session day, for the end-of-block state.
    let blockEnd: Date?
    let zoom: Namespace.ID
    /// Opens the workouts, for a session on a rest day.
    let trainAnyway: () -> Void

    var body: some View {
        if next == nil, let blockEnd, day > blockEnd {
            BlockFinished()
        } else {
            rest
        }
    }

    private var rest: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                DayLabel.text(for: day)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text("Rest")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Your body adapts to training on rest days. An easy walk is fine.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let next {
                let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: day), to: next.date).day ?? 0
                BigFigure(value: "\(days)", unit: days == 1 ? "day to your next session" : "days to your next session")
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("next")
                    NavigationLink(value: next) { SessionRow(session: next) }
                        .buttonStyle(.plain)
                        .zoomSource(next.id, in: zoom)
                }
            } else {
                // An empty baseline where the shape would be: nothing to do.
                Hairline()
            }
            if Calendar.current.isDateInToday(day) {
                Button("Train anyway", action: trainAnyway)
                    .buttonStyle(.secondary)
                    .accessibilityHint(Text("Choose an easy session or one of your workouts. The plan stays as it is."))
            }
        }
    }
}

/// The block is over: what it added up to, and the next one.
private struct BlockFinished: View {
    @State private var confirming = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("This block is done")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Progress shows what changed. The next block starts from your fitness now and keeps your sessions, tests and records.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Plan the next block") { confirming = true }
                .buttonStyle(.primary)
        }
        .confirmationDialog("Plan the next block?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Plan the next block") { environment.training.reset() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("You'll answer a few questions again. Finished sessions, fitness and records stay.")
        }
    }
}

/// This iPhone made a plan while the account had another: the athlete picks one. Nothing is
/// overwritten until they do, and finished sessions from both stay.
private struct TwoPlansCard: View {
    let local: TrainingBlock
    let remote: PlanSync.RemotePlan
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Two plans")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Your account has a plan that started \(Text(remote.block.startDate, format: .dateTime.day().month(.wide))). This iPhone has one that started \(Text(local.startDate, format: .dateTime.day().month(.wide))). Finished sessions from both stay either way.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: Spacing.small) {
                Button("Keep this iPhone's plan") { environment.planSync.keepThisPlan() }
                    .buttonStyle(.primary)
                Button("Use the account's plan") { environment.planSync.useAccountPlan() }
                    .buttonStyle(.secondary)
            }
        }
        .card()
    }
}

/// What the rules changed after the last session.
private struct PlanChangeNote: View {
    let line: LocalizedStringResource
    let rating: EffortRating?
    @State private var appeared = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .symbolEffect(.rotate.byLayer, options: .nonRepeating, value: appeared)
                .foregroundStyle(KestaColor.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("plan changed")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
                Text(line)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let rating {
                    Text("After a session you rated \(Text(String(localized: rating.name).lowercased()).foregroundStyle(KestaColor.ink)).")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
        .onAppear { appeared = true }
    }
}

/// A session that stopped when Kesta closed: pick it up paused where it stopped, save what was
/// done, or throw it away.
private struct InterruptedSessionCard: View {
    let journal: SessionJournal
    @State private var confirmingDiscard = false
    @Environment(SessionLauncher.self) private var launcher
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                HStack(alignment: .firstTextBaseline) {
                    Text(journal.isFinished ? "not saved" : "stopped")
                    Spacer()
                    Text("closed \(Text(journal.savedAt, format: .dateTime.hour().minute()))")
                }
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                Text(journal.isFinished ? "Your session isn't saved yet" : "Your session stopped")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(Text(SessionCopy.name(for: journal.session)).foregroundStyle(KestaColor.ink)), \(Text(Duration.seconds(journal.engine.elapsed), format: .time(pattern: .minuteSecond))) done.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            StructureStrip(steps: journal.engine.steps, current: journal.isFinished ? nil : journal.engine.index, currentProgress: journal.engine.stepProgress)
                .frame(height: 40)
                .accessibilityHidden(true)

            VStack(spacing: Spacing.small) {
                if journal.canResume {
                    Button("Pick up where you stopped") {
                        launcher.running = SessionLaunch(session: journal.session, journal: journal, resume: true)
                    }
                    .buttonStyle(.primary)
                }
                Button("Save what you did") {
                    launcher.running = SessionLaunch(session: journal.session, journal: journal, resume: false)
                }
                .buttonStyle(.secondary)
                Button("Discard", role: .destructive) { confirmingDiscard = true }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                    .contentShape(.rect)
            }
        }
        .card()
        .confirmationDialog("Discard this session?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard session", role: .destructive) {
                withAnimation(.kestaFade) { environment.discardInterruptedSession() }
            }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("What you did won't be saved here or in Apple Health.")
        }
    }
}

/// Starts a session full screen. The session is presented from `MainView`, so it stays up
/// while the screens behind it change.
struct StartSessionButton: View {
    let session: PlannedSession
    let store: TrainingStore
    var title: LocalizedStringResource = "Start"
    @Environment(SessionLauncher.self) private var launcher

    var body: some View {
        Button {
            launcher.running = SessionLaunch(session: session)
        } label: {
            Text(title)
        }
        .buttonStyle(.primary)
        .accessibilityHint(Text("\(Text(SessionCopy.name(for: session))), \(session.displayMinutes) minutes"))
    }
}

/// The session running full screen, if any.
@MainActor
@Observable
final class SessionLauncher {
    var running: SessionLaunch?
}

/// A session to run: a fresh start, or one picked up from its journal.
struct SessionLaunch: Identifiable {
    let id = UUID()
    let session: PlannedSession
    var journal: SessionJournal?
    /// With a journal: carry on where it stopped, or end it there for the debrief.
    var resume = false
}

#Preview("Week shapes") {
    let structure = SessionBuilder.norwegian4x4(reps: 4)
    HStack {
        ForEach(0..<7, id: \.self) { index in
            DayShape(session: index.isMultiple(of: 2) ? PlannedSession(date: .now, archetype: .norwegian4x4, mode: .indoorBike, structure: structure) : nil, done: index == 2)
                .frame(height: 14)
        }
    }
    .padding()
    .background(KestaColor.ground)
}

#Preview("Plan change") {
    PlanChangeNote(line: "Thu 26 Nov: 4 reps → 3", rating: nil)
        .padding()
        .background(KestaColor.ground)
}
