import SwiftUI
import TrainingKit

/// The whole block, week by week.
struct PlanView: View {
    let store: TrainingStore

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let block = store.snapshot?.block {
                        let current = currentWeekIndex(in: block)
                        VStack(alignment: .leading, spacing: Spacing.xLarge) {
                            BlockSummary(block: block, fitness: store.snapshot?.currentFitness ?? block.startingFitness, currentWeek: current)
                            // Spacing goes after each week: a stack's spacing would also part a header from its rows.
                            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                ForEach(block.weeks) { week in
                                    Section {
                                        VStack(spacing: 0) {
                                            ForEach(Array(week.sessions.enumerated()), id: \.element.id) { index, session in
                                                if index > 0 { Divider().overlay(KestaColor.hairline) }
                                                NavigationLink(value: session) { SessionRow(session: session) }
                                                    .buttonStyle(.plain)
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
                        .padding(.bottom, Spacing.huge)
                        .onAppear { proxy.scrollTo(current, anchor: .top) }
                    }
                }
                .background(KestaColor.ground)
                .navigationTitle("Plan")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: PlannedSession.self) { session in
                    if let completed = store.completed(for: session.id) {
                        CompletedSessionView(completed: completed)
                    } else {
                        SessionDetailView(session: session, store: store)
                    }
                }
                .tint(KestaColor.ink)
            }
        }
    }

    private func currentWeekIndex(in block: TrainingBlock) -> Int {
        TodayView.week(containing: .now, in: block)?.index ?? 0
    }
}

/// Where the block is going: fitness now, the target, and how far through.
private struct BlockSummary: View {
    let block: TrainingBlock
    let fitness: FitnessEstimate
    let currentWeek: Int

    var body: some View {
        let done = block.sessions.filter { $0.status == .completed }.count
        VStack(alignment: .leading, spacing: Spacing.large) {
            StatRow {
                Stat(value: fitness.vo2Max.formatted(.number.precision(.fractionLength(1))), unit: "vo2 max now", style: .title)
                Stat(value: block.targetVO2Max.formatted(.number.precision(.fractionLength(1))), unit: "target", style: .title)
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                ProgressLine(progress: Double(done) / Double(max(block.sessions.count, 1)))
                Text("Week \(currentWeek + 1) of \(block.weeks.count) · \(done) of \(block.sessions.count) sessions done")
                    .font(.numeral(.footnote))
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .padding(.top, Spacing.small)
        .accessibilityElement(children: .combine)
    }
}

private struct WeekHeader: View {
    let week: PlanWeek
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.small))
        layout {
            Text("Week \(week.index + 1)")
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
            Text(week.isLighter ? "\(Text(week.phase.name)), lighter" : "\(Text(week.phase.name))")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            if isCurrent {
                Text("now")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.signal)
            }
        }
        .padding(.vertical, Spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.ground)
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
