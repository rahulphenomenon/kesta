import SwiftUI
import TrainingKit

/// The whole block, week by week.
struct PlanView: View {
    let store: TrainingStore

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if let block = store.snapshot?.block {
                        ForEach(block.weeks) { week in
                            Section {
                                ForEach(week.sessions) { session in
                                    NavigationLink(value: session) { SessionRow(session: session) }
                                        .listRowBackground(KestaColor.panel)
                                        // SessionRow carries its own vertical padding.
                                        .listRowInsets(.vertical, Spacing.xSmall)
                                }
                            } header: {
                                WeekHeader(week: week, isCurrent: week.index == currentWeekIndex(in: block))
                            }
                            .id(week.index)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(KestaColor.ground)
                .navigationTitle("Plan")
                .navigationSubtitle(subtitle)
                .navigationDestination(for: PlannedSession.self) { SessionDetailView(session: $0) }
                .onAppear {
                    if let block = store.snapshot?.block { proxy.scrollTo(currentWeekIndex(in: block), anchor: .top) }
                }
            }
        }
    }

    private var subtitle: LocalizedStringResource {
        guard let block = store.snapshot?.block else { return "" }
        return "Week \(currentWeekIndex(in: block) + 1) of \(block.weeks.count)"
    }

    private func currentWeekIndex(in block: TrainingBlock) -> Int {
        TodayView.week(containing: .now, in: block)?.index ?? 0
    }
}

private struct WeekHeader: View {
    let week: PlanWeek
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text("Week \(week.index + 1)")
                .font(.headline)
                .foregroundStyle(isCurrent ? KestaColor.coach : KestaColor.ink)
            Text(week.phase.name)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
            if week.isLighter {
                Text("Lighter week")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            Spacer()
            if isCurrent {
                Text("This week")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KestaColor.coach)
            }
        }
        .textCase(nil)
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
