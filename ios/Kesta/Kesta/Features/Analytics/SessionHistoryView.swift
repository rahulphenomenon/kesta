import SwiftUI
import TrainingKit

/// Every finished session, newest first, by month. Each opens its receipt.
struct SessionHistoryView: View {
    let sessions: [CompletedSession]
    let block: TrainingBlock

    private var months: [(month: Date, sessions: [CompletedSession])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: sessions) { session in
            calendar.dateInterval(of: .month, for: session.record.startedAt)?.start ?? session.record.startedAt
        }
        return grouped.keys.sorted(by: >).map { month in
            (month: month, sessions: (grouped[month] ?? []).sorted { $0.record.startedAt > $1.record.startedAt })
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.xxLarge) {
                ForEach(months, id: \.month) { group in
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        GroupLabel(
                            "\(group.month.formatted(.dateTime.month(.wide).year()).lowercased())",
                            trailing: "\(ProgressCopy.total(group.sessions.map(\.record.activeSeconds).reduce(0, +)))"
                        )
                        VStack(spacing: 0) {
                            ForEach(Array(group.sessions.enumerated()), id: \.element.id) { index, session in
                                if index > 0 { Hairline() }
                                NavigationLink(value: ReceiptLink(id: session.id)) {
                                    HistoryRow(session: session, planned: ProgressModel.planned(for: session, in: block))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationTitle("All sessions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HistoryRow: View {
    let session: CompletedSession
    let planned: PlannedSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let record = session.record
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .center, spacing: Spacing.medium) {
            AdaptiveRow(stacked: stacked) {
                Text(record.startedAt, format: .dateTime.weekday(.abbreviated).day())
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(minWidth: stacked ? nil : 64, alignment: .leading)
                HStack(spacing: Spacing.small) {
                    Image(systemName: record.mode.symbol)
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                        .accessibilityHidden(true)
                    Text(SessionCopy.name(for: planned))
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !stacked { Spacer(minLength: Spacing.small) }
                Text(ProgressCopy.total(record.activeSeconds))
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(Text(record.startedAt, format: .dateTime.weekday(.wide).day().month(.wide))), \(Text(SessionCopy.name(for: planned))), \(Text(record.mode.name)), \(ProgressCopy.total(record.activeSeconds))\(record.endedEarly ? Text(", ended early") : Text(verbatim: ""))"))
    }
}
