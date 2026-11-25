import SessionKit
import SwiftUI
import TrainingKit

/// The daily screen: the week at a glance, and what to do today.
struct TodayView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var showingSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    let block = snapshot.block
                    VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                        WeekStrip(days: Self.calendarWeek(containing: .now), sessions: block.sessions, selection: $selectedDay)

                        if let interrupted = environment.interruptedSession {
                            InterruptedSessionCard(journal: interrupted)
                                .transition(.opacity)
                        }

                        Group {
                            if let session = block.sessions.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
                                if session.status == .completed {
                                    DoneCard(session: session, completed: store.completed(for: session.id))
                                } else {
                                    SessionCard(session: session, store: store)
                                }
                            } else {
                                RestCard(next: block.sessions.first { $0.date > selectedDay && $0.status == .planned })
                            }
                        }
                        .id(selectedDay)
                        .transition(.opacity)

                        if let adjustment = snapshot.lastAdjustment, let line = adjustment.summary,
                           adjustment.sessionDate >= Calendar.current.startOfDay(for: .now) {
                            AdjustmentNote(line: line)
                        }

                        let upcoming = block.sessions.filter { $0.status == .planned && $0.date > max(selectedDay, Calendar.current.startOfDay(for: .now)) }.prefix(4)
                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: Spacing.small) {
                                Text("Coming up")
                                    .font(.headline)
                                    .foregroundStyle(KestaColor.ink)
                                    .accessibilityAddTraits(.isHeader)
                                VStack(spacing: 0) {
                                    ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, session in
                                        if index > 0 { Divider().overlay(KestaColor.hairline) }
                                        NavigationLink(value: session) { SessionRow(session: session) }
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.page)
                    .padding(.top, Spacing.small)
                    .padding(.bottom, Spacing.huge)
                    .animation(reduceMotion ? nil : .kestaFade, value: selectedDay)
                }
            }
            .background(KestaColor.ground)
            .navigationTitle(Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PlannedSession.self) { session in
                if let completed = store.completed(for: session.id) {
                    CompletedSessionView(completed: completed)
                } else {
                    SessionDetailView(session: session, store: store)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .tint(KestaColor.ink)
            .sheet(isPresented: $showingSettings) {
                SettingsView(store: store, systemCheck: systemCheck)
            }
        }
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
    static func calendarWeek(containing date: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }
}

// MARK: - Week strip

/// Seven days. A filled dot is a session done, an open dot one to come; no dot is rest.
private struct WeekStrip: View {
    let days: [Date]
    let sessions: [PlannedSession]
    @Binding var selection: Date

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let session = sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                let isSelected = Calendar.current.isDate(day, inSameDayAs: selection)
                let isToday = Calendar.current.isDateInToday(day)
                Button {
                    selection = day
                } label: {
                    VStack(spacing: Spacing.small) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.numeral(.caption))
                            .foregroundStyle(KestaColor.inkMuted)
                        Text(day, format: .dateTime.day())
                            .font(.numeral(.body, weight: isToday ? .semibold : .regular))
                            .foregroundStyle(isSelected ? KestaColor.ground : (isToday ? KestaColor.signal : KestaColor.ink))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(isSelected ? KestaColor.ink : .clear))
                        Group {
                            switch session?.status {
                            case .completed?: Circle().fill(KestaColor.ink)
                            case .planned?: Circle().strokeBorder(KestaColor.ink, lineWidth: 1.25)
                            case .skipped?: Circle().strokeBorder(KestaColor.inkFaint, lineWidth: 1.25)
                            case nil: Color.clear
                            }
                        }
                        .frame(width: 6, height: 6)
                    }
                    .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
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
        guard let session else { return Text("\(prefix), rest day") }
        let status: Text = session.status == .completed ? Text(", done") : Text(verbatim: "")
        return Text("\(prefix), \(Text(SessionCopy.name(for: session)))\(status)")
    }
}

// MARK: - Cards

/// A planned session: what it is, why, its shape, and Start.
private struct SessionCard: View {
    let session: PlannedSession
    let store: TrainingStore

    var body: some View {
        let isToday = DayLabel.isToday(session.date)
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("\(DayLabel.text(for: session.date)) · \(Text(session.mode.name))")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: session))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(SessionCopy.purpose(of: session.archetype))
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            StructureStrip(structure: session.structure)
                .frame(height: 64)

            if session.benchmark != nil {
                TestChooser(session: session, store: store)
            }

            StatRow {
                Stat(value: "\(session.displayMinutes)", unit: "min")
                Stat(value: String(localized: session.structure.peakEffort.name).lowercased(), unit: "peak effort")
                Stat(value: "\(session.structure.peakEffort.rpe.lowerBound)–\(session.structure.peakEffort.rpe.upperBound)", unit: "rpe")
            }

            VStack(spacing: Spacing.small) {
                // A missed session is never made up later (docs/TRAINING.md §4), so only today's starts.
                if isToday {
                    StartSessionButton(session: session, store: store)
                }
                NavigationLink(value: session) {
                    Text("See every step")
                }
                .buttonStyle(.secondary)
            }
        }
    }
}

/// A session already done. Its record may be missing if it was finished on another iPhone
/// before history synced.
private struct DoneCard: View {
    let session: PlannedSession
    let completed: CompletedSession?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(completed?.record.endedEarly == true ? "\(DayLabel.text(for: session.date)) · ended early" : "\(DayLabel.text(for: session.date)) · done")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: session))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
            }
            if let record = completed?.record {
                StructureStrip(steps: record.steps.map { SessionStep($0.role, .time(seconds: max($0.actualSeconds, 1)), $0.effort) }, current: nil, currentProgress: 0)
                    .frame(height: 64)
                StatRow {
                    Stat(value: Duration.seconds(record.activeSeconds).formatted(.time(pattern: .minuteSecond)), unit: "time")
                    if record.plannedWorkReps > 1 {
                        Stat(value: "\(record.completedWorkReps)/\(record.plannedWorkReps)", unit: "reps")
                    }
                    if let rating = record.rating {
                        Stat(value: String(localized: rating.name).lowercased(), unit: "felt")
                    }
                }
                if let note = completed?.note {
                    Text(note)
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                NavigationLink(value: session) {
                    Text("See the session")
                }
                .buttonStyle(.secondary)
            } else {
                StructureStrip(structure: session.structure)
                    .frame(height: 64)
            }
        }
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
        VStack(alignment: .leading, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(journal.isFinished ? "Your session isn't saved yet" : "Your session stopped")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                Text("\(Text(SessionCopy.name(for: journal.session)).foregroundStyle(KestaColor.ink)), \(Text(Duration.seconds(journal.engine.elapsed), format: .time(pattern: .minuteSecond))) done. Kesta closed at \(Text(journal.savedAt, format: .dateTime.hour().minute())).")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

private struct RestCard: View {
    let next: PlannedSession?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Rest")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
            Text("Your body adapts to training on rest days. An easy walk is fine.")
                .font(.body)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let next {
                Text("Next: \(DayLabel.text(for: next.date)), \(Text(SessionCopy.name(for: next)))")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                    .padding(.top, Spacing.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// What the rules changed after the last session.
private struct AdjustmentNote: View {
    let line: LocalizedStringResource

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .foregroundStyle(KestaColor.signal)
                .accessibilityHidden(true)
            Text("Adjusted \(Text(line).foregroundStyle(KestaColor.ink))")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
