import SwiftUI
import TrainingKit

/// Progress: VO2 max over the block, the fastest efforts from outdoor sessions, and how the
/// training is adding up. Read-only; every number comes from a measured session or estimate.
struct AnalyticsView: View {
    let store: TrainingStore
    @State private var model = ProgressModel()
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    let points = ProgressModel.fitnessPoints(for: snapshot, health: model.health.vo2Max)
                    let records = PersonalRecords.records(for: ProgressModel.activities(for: snapshot, glasses: environment.lens.sessions, health: model.health.workouts))
                    let bases = model.raceBases(for: snapshot)
                    let predictions = RaceDistance.predicted.compactMap { RacePrediction.predict($0, from: bases) }
                    VStack(alignment: .leading, spacing: Spacing.huge) {
                        FitnessSection(
                            points: points,
                            target: snapshot.block.targetVO2Max,
                            block: snapshot.block,
                            nextTest: ProgressModel.nextTest(in: snapshot.block),
                            projection: ProgressModel.projection(for: snapshot, points: points)
                        )
                        if environment.health.isAvailable, environment.health.access == .notAsked || environment.health.hasNewReadTypes {
                            HealthAccessRow(health: environment.health) {
                                await model.loadHealth(from: environment.health)
                            }
                        }
                        TrainingMixSection(split: ProgressModel.weekSplit(for: snapshot))
                        if !records.isEmpty {
                            RecordsSection(records: records, receipts: Set(snapshot.sessions.map(\.id)))
                        }
                        let groups = model.effortGroups(for: snapshot)
                        if !groups.isEmpty {
                            BestEffortsSection(groups: groups, walksOnly: !snapshot.profile.modes.contains(.outdoorRun), block: snapshot.block)
                        }
                        if !predictions.isEmpty {
                            RacePredictionsSection(predictions: predictions)
                        }
                        if !model.health.restingHeartRate.isEmpty || !model.health.heartRateRecovery.isEmpty {
                            HealthTrendsSection(restingHeartRate: model.health.restingHeartRate, heartRateRecovery: model.health.heartRateRecovery)
                        }
                        ConsistencySection(consistency: ProgressModel.consistency(for: snapshot), block: snapshot.block, showsMachines: records.isEmpty)
                        if !snapshot.sessions.isEmpty {
                            NavigationLink {
                                SessionHistoryView(sessions: snapshot.sessions, block: snapshot.block)
                            } label: {
                                ChevronRow(title: "All sessions · \(snapshot.sessions.count)")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Spacing.page)
                    .padding(.top, Spacing.small)
                    .padding(.bottom, Spacing.huge)
                }
            }
            .background(KestaColor.ground)
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ReceiptLink.self) { link in
                if let completed = store.snapshot?.sessions.first(where: { $0.id == link.id }) {
                    CompletedSessionView(completed: completed)
                }
            }
            .task(id: store.snapshot?.sessions.map(\.id)) {
                model.measure(store.snapshot?.sessions ?? [])
            }
            .task {
                await model.loadHealth(from: environment.health)
            }
            .refreshable {
                await model.loadHealth(from: environment.health)
            }
            .tint(KestaColor.ink)
        }
    }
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
