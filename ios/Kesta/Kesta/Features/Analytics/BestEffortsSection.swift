import SwiftUI
import TrainingKit

/// The fastest time over each standard distance, from the GPS on outdoor sessions. A distance
/// no session has covered says what would set it.
struct BestEffortsSection: View {
    let groups: [ProgressModel.EffortGroup]
    /// The athlete walks outdoors but doesn't run, so the prompts say walk.
    let walksOnly: Bool
    let block: TrainingBlock

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            ForEach(groups) { group in
                if let first = group.entries.first, group.entries.allSatisfy({ $0.best == nil }) {
                    // Nothing set yet: one honest line instead of a column of dashes.
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        ProgressLabel(title: title(for: group.kind))
                        Text(firstRecordPrompt(for: first.distance, kind: group.kind))
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    ProgressLabel(title: title(for: group.kind))
                    // Only the shortest distance still to set says how; the rest wait quietly.
                    let next = group.entries.first { $0.best == nil }?.distance
                    VStack(spacing: 0) {
                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Hairline() }
                            if let best = entry.best {
                                NavigationLink(value: ReceiptLink(id: best.session.id)) {
                                    BestEffortRow(entry: entry, effort: best.effort, session: best.session, kind: group.kind, name: ProgressModel.planned(for: best.session, in: block))
                                }
                                .buttonStyle(.plain)
                            } else {
                                UnsetEffortRow(distance: entry.distance, prompt: entry.distance == next ? prompt(for: entry.distance, kind: group.kind) : nil)
                            }
                        }
                    }
                }
                }
            }
            if groups.contains(where: { $0.entries.contains { $0.best != nil } }) {
                Text("The fastest stretch of any outdoor session, timed by GPS. Paused time counts.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func firstRecordPrompt(for distance: BestEffortDistance, kind: ProgressModel.EffortGroup.Kind) -> LocalizedStringResource {
        let name = String(localized: distance.name)
        switch kind {
        case .onBike: return "Ride \(name) outdoors to set your first record."
        case .onFoot: return walksOnly ? "Walk \(name) outdoors to set your first record." : "Run \(name) outdoors to set your first record."
        }
    }

    private func prompt(for distance: BestEffortDistance, kind: ProgressModel.EffortGroup.Kind) -> LocalizedStringResource {
        kind == .onBike ? distance.ridePrompt() : distance.prompt(walks: walksOnly)
    }

    private func title(for kind: ProgressModel.EffortGroup.Kind) -> LocalizedStringResource {
        switch kind {
        case .onFoot: walksOnly ? "best efforts · walking" : "best efforts · running"
        case .onBike: "best efforts · cycling"
        }
    }
}

private struct BestEffortRow: View {
    let entry: ProgressModel.EffortEntry
    let effort: BestEfforts.Effort
    let session: CompletedSession
    let kind: ProgressModel.EffortGroup.Kind
    let name: PlannedSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .center, spacing: Spacing.medium) {
            AdaptiveRow(stacked: stacked) {
                Text(entry.distance.name)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .frame(minWidth: stacked ? nil : 124, alignment: .leading)
                Text(ProgressCopy.clock(effort.seconds))
                    .font(.numeral(.title3))
                    .foregroundStyle(KestaColor.ink)
                if !stacked { Spacer(minLength: Spacing.small) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: Spacing.xxSmall) {
                    Text(rate)
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.ink)
                    Text(session.record.startedAt, format: ProgressCopy.shortDate)
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Best \(Text(entry.distance.name)): \(spokenTime), \(rate)"))
        .accessibilityValue(Text("\(Text(SessionCopy.name(for: name))), \(Text(session.record.startedAt, format: .dateTime.weekday(.wide).day().month(.wide)))"))
        .accessibilityHint(Text("Opens the session"))
    }

    /// Pace on foot, speed on the bike.
    private var rate: String {
        if kind == .onBike {
            let speed = RouteFormat.speed(effort.speed)
            return "\(speed.value) \(String(localized: speed.unit))"
        }
        guard let pace = RouteFormat.pace(effort.speed) else { return "" }
        return "\(pace.value) \(String(localized: pace.unit))"
    }

    private var spokenTime: String {
        Duration.seconds(Int(effort.seconds.rounded())).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

private struct UnsetEffortRow: View {
    let distance: BestEffortDistance
    /// What would set it, on the next one to set only.
    let prompt: LocalizedStringResource?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        AdaptiveRow(stacked: stacked) {
            Text(distance.name)
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : 124, alignment: .leading)
            if let prompt {
                Text(prompt)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(verbatim: "—")
                    .font(.numeral(.title3))
                    .foregroundStyle(KestaColor.inkFaint)
                    .accessibilityLabel(Text("Not set yet"))
            }
            if !stacked { Spacer(minLength: 0) }
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Best efforts, none set yet") {
    VStack(spacing: 0) {
        ForEach(Array(BestEffortDistance.distances(for: .outdoorRun).enumerated()), id: \.element) { index, distance in
            if index > 0 { Hairline() }
            UnsetEffortRow(distance: distance, prompt: index == 0 ? distance.prompt(walks: false) : nil)
        }
    }
    .padding()
    .background(KestaColor.ground)
}
