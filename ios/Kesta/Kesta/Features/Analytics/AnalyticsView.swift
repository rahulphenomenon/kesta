import SwiftUI
import TrainingKit

/// Progress: how it's going in one sentence, VO2 max over the block, the fastest efforts from
/// outdoor sessions, and how the training is adding up. Read-only; every number comes from a
/// measured session or estimate.
struct AnalyticsView: View {
    let store: TrainingStore
    @State private var model = ProgressModel()
    /// Moves at midnight, so "this week" stays this week while the tab is open.
    @State private var today = Calendar.current.startOfDay(for: .now)
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let snapshot = store.snapshot, let summary = model.summary {
                        content(snapshot, summary)
                    } else {
                        ProgressPlaceholder()
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ReceiptLink.self) { link in
                if let completed = store.snapshot?.sessions.first(where: { $0.id == link.id }) {
                    CompletedSessionView(completed: completed)
                }
            }
            .currentDay($today)
            .task(id: model.inputs(for: store.snapshot, glasses: environment.lens.sessions, today: today)) {
                await model.summarize(store.snapshot, glasses: environment.lens.sessions)
            }
            .task(id: store.snapshot?.sessions.map(\.id)) {
                await model.measure(store.snapshot?.sessions ?? [])
            }
            // Access is read at launch, sometimes after this tab first appears.
            .task(id: environment.health.access) {
                await model.loadHealth(from: environment.health)
            }
            .refreshable {
                await model.loadHealth(from: environment.health)
            }
            .tint(KestaColor.ink)
        }
    }

    private func content(_ snapshot: TrainingStore.Snapshot, _ summary: ProgressSummary) -> some View {
        VStack(alignment: .leading, spacing: Spacing.huge) {
            ProgressLead(summary: summary, weeks: snapshot.block.weeks.count, isReadingHealth: model.isReadingHealth && model.health.isEmpty)
            FitnessSection(
                points: summary.points,
                headline: summary.headline,
                target: snapshot.block.targetVO2Max,
                block: snapshot.block,
                nextTest: summary.nextTest,
                projection: summary.projection
            )
            if environment.health.isAvailable, environment.health.access == .notAsked || environment.health.hasNewReadTypes {
                HealthAccessRow(health: environment.health) {
                    await model.loadHealth(from: environment.health)
                }
            }
            TrainingMixSection(split: summary.split)
            if !summary.records.isEmpty {
                RecordsSection(records: summary.records, receipts: Set(snapshot.sessions.map(\.id)))
            }
            if !summary.efforts.isEmpty {
                BestEffortsSection(groups: summary.efforts, walksOnly: !snapshot.profile.modes.contains(.outdoorRun), sessions: summary.sessions)
            }
            if !summary.predictions.isEmpty {
                RacePredictionsSection(predictions: summary.predictions)
            }
            if !model.health.restingHeartRate.isEmpty || !model.health.heartRateRecovery.isEmpty {
                HealthTrendsSection(restingHeartRate: model.health.restingHeartRate, heartRateRecovery: model.health.heartRateRecovery)
            }
            ConsistencySection(consistency: summary.consistency, sessions: summary.sessions, showsMachines: summary.records.isEmpty)
            if !snapshot.sessions.isEmpty {
                NavigationLink {
                    SessionHistoryView(sessions: snapshot.sessions, lookup: summary.sessions)
                } label: {
                    ChevronRow(title: "All sessions · \(snapshot.sessions.count)")
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// How it's going, in one sentence, with where the athlete is in the plan. Two values are only
/// compared when they were measured the same way.
private struct ProgressLead: View {
    let summary: ProgressSummary
    let weeks: Int
    let isReadingHealth: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(ProgressCopy.sentence(for: summary.headline, finished: summary.consistency.done))
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Week \(summary.week + 1) of \(weeks) · \(summary.consistency.done) of \(summary.consistency.due) sessions done so far")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if isReadingHealth {
                HStack(spacing: Spacing.small) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(KestaColor.inkMuted)
                    Text("Reading Apple Health")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The page's outline while the figures are worked out. It waits a moment before showing, since
/// they're nearly always ready first.
private struct ProgressPlaceholder: View {
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            block(height: 28, width: 260)
            block(height: 88, width: 180)
            block(height: 200)
            block(height: 96)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(shown ? 1 : 0)
        .animation(.kestaFade, value: shown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Working out your progress"))
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            shown = !Task.isCancelled
        }
    }

    private func block(height: CGFloat, width: CGFloat? = nil) -> some View {
        RoundedRectangle(cornerRadius: Radius.small)
            .fill(KestaColor.surface)
            .frame(maxWidth: width ?? .infinity)
            .frame(height: height)
    }
}

#Preview("Working it out") {
    ProgressPlaceholder()
        .padding()
        .background(KestaColor.ground)
}

/// Opens a finished session's receipt.
struct ReceiptLink: Hashable {
    let id: UUID
}

/// A lowercase label over a section, with an optional figure on the right. The two stack when
/// they don't fit on one line, at large text sizes.
struct ProgressLabel: View {
    let title: LocalizedStringResource
    var trailing: LocalizedStringResource?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            GroupLabel(title, trailing: trailing)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(title)
                    .accessibilityAddTraits(.isHeader)
                if let trailing { Text(trailing) }
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, Spacing.xSmall)
    }
}
