import SwiftUI
import TrainingKit

/// Progress: VO2 max over the block, the fastest efforts from outdoor sessions, and how the
/// training is adding up. Read-only; every number comes from a measured session or estimate.
struct AnalyticsView: View {
    let store: TrainingStore
    @State private var model = ProgressModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    VStack(alignment: .leading, spacing: Spacing.huge) {
                        FitnessSection(
                            points: ProgressModel.fitnessPoints(for: snapshot),
                            target: snapshot.block.targetVO2Max,
                            block: snapshot.block,
                            nextTest: ProgressModel.nextTest(in: snapshot.block)
                        )
                        let groups = model.effortGroups(for: snapshot)
                        if !groups.isEmpty {
                            BestEffortsSection(groups: groups, walksOnly: !snapshot.profile.modes.contains(.outdoorRun), block: snapshot.block)
                        }
                        ConsistencySection(consistency: ProgressModel.consistency(for: snapshot), block: snapshot.block)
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
