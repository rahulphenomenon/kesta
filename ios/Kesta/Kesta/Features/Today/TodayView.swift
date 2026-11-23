import SwiftUI
import TrainingKit

/// The daily screen: this week at a glance, and what to do today and why.
struct TodayView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var showingSettings = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                if let block = store.snapshot?.block {
                    VStack(alignment: .leading, spacing: Spacing.xLarge) {
                        WeekStrip(days: Self.calendarWeek(containing: .now), sessions: block.sessions, selection: $selectedDay)

                        if let session = block.sessions.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
                            NavigationLink(value: session) {
                                HeroCard(session: session)
                            }
                            .buttonStyle(PressableStyle())
                            .id(session.id)
                        } else {
                            RestCard(next: block.sessions.first { $0.date > selectedDay })
                        }

                        let upcoming = block.sessions.filter { $0.date > selectedDay }.prefix(3)
                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: Spacing.medium) {
                                Text("Coming up")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(KestaColor.ink)
                                    .accessibilityAddTraits(.isHeader)
                                VStack(spacing: 0) {
                                    ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, session in
                                        if index > 0 { Divider().overlay(KestaColor.hairline) }
                                        NavigationLink(value: session) { SessionRow(session: session) }
                                            .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, Spacing.large)
                                .background(KestaColor.panel, in: .rect(cornerRadius: 16))
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.large)
                    .padding(.bottom, Spacing.xLarge)
                    .animation(.snappy(duration: 0.3), value: selectedDay)
                }
            }
            .background(KestaColor.ground)
            .navigationTitle("Today")
            // At accessibility sizes the bar subtitle truncates; the week strip shows the date.
            .navigationSubtitle(dynamicTypeSize.isAccessibilitySize ? Text(verbatim: "") : Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)))
            .navigationDestination(for: PlannedSession.self) { SessionDetailView(session: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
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

/// Seven days with a marker bar under each training day, as tall as its hardest effort.
private struct WeekStrip: View {
    let days: [Date]
    let sessions: [PlannedSession]
    @Binding var selection: Date

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            ForEach(days, id: \.self) { day in
                let session = sessions.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                let isSelected = Calendar.current.isDate(day, inSameDayAs: selection)
                let isToday = Calendar.current.isDateInToday(day)
                let isPast = day < Calendar.current.startOfDay(for: .now)
                Button {
                    selection = day
                } label: {
                    VStack(spacing: Spacing.xSmall) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.85) : KestaColor.inkMuted)
                        Text(day, format: .dateTime.day())
                            .font(.notation(.title3))
                            .foregroundStyle(isSelected ? Color.white : (isPast ? KestaColor.inkMuted : KestaColor.ink))
                        ZStack(alignment: .bottom) {
                            Color.clear.frame(height: 14)
                            if let session {
                                Capsule()
                                    .fill(isSelected ? Color.white : session.structure.peakEffort.color.opacity(isPast ? 0.35 : 1))
                                    .frame(width: 14, height: max(4, 14 * session.structure.peakEffort.profileHeight))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 76)
                    .background {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(isSelected ? KestaColor.tint : KestaColor.panel)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(isToday && !isSelected ? KestaColor.tint : .clear, lineWidth: 2)
                    }
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.selection, trigger: isSelected)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(day: day, session: session, isToday: isToday))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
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
        return Text("\(prefix), \(Text(SessionCopy.name(for: session))), \(Text(session.structure.peakEffort.name))")
    }
}

// MARK: - Cards

/// Today's session, front and centre.
private struct HeroCard: View {
    let session: PlannedSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                // The screen is already titled Today; other days name themselves.
                Group {
                    if DayLabel.isToday(session.date) {
                        Text(session.mode.name)
                    } else {
                        Text("\(DayLabel.text(for: session.date)) · \(Text(session.mode.name))")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: session))
                    .font(.title.weight(.bold))
                    .foregroundStyle(KestaColor.ink)
                Text(SessionCopy.purpose(of: session.archetype))
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            StructureStrip(structure: session.structure, animated: true)
                .frame(height: 56)

            AdaptiveRow(stacked: stacked) {
                Text("\(session.structure.totalMinutes) min")
                    .font(.notation(.headline))
                    .foregroundStyle(KestaColor.ink)
                EffortTag(level: session.structure.peakEffort)
                Text(session.structure.peakEffort.rpeLabel)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                if !stacked {
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(Spacing.large)
        .background(KestaColor.panel, in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows every step of the session"))
    }
}

private struct RestCard: View {
    let next: PlannedSession?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Rest day")
                .font(.title.weight(.bold))
                .foregroundStyle(KestaColor.ink)
            Text("Rest is when your body adapts to the work. Easy walking is fine.")
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let next {
                Text("Next: \(DayLabel.text(for: next.date)), \(Text(SessionCopy.name(for: next)))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KestaColor.coach)
                    .padding(.top, Spacing.xSmall)
            }
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.panel, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

