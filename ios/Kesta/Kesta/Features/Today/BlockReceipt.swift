import SwiftUI
import TrainingKit

/// The end of a block, printed like a session's receipt: every session as a bar, what it all
/// came to, and how fitness moved. Every figure is counted or measured; a change in VO2 max is
/// claimed only between two values measured the same way.
struct BlockReceipt: View {
    let snapshot: TrainingStore.Snapshot
    let planNext: () -> Void

    var body: some View {
        let block = snapshot.block
        let summary = BlockSummary(of: block, records: snapshot.sessions.map(\.record), fitness: snapshot.fitnessHistory ?? [])
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("This block is done")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(Self.sentence(for: summary))
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            receipt(summary, block: block)
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Button("Plan the next block", action: planNext)
                    .buttonStyle(.primary)
                Text("It starts from your fitness now. Your sessions, tests and records stay.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func receipt(_ summary: BlockSummary, block: TrainingBlock) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text("^[\(summary.weeks) week](inflect: true)")
                Spacer(minLength: Spacing.small)
                if let end = block.endDate {
                    Text(block.startDate..<max(end, block.startDate), format: .interval.day().month(.abbreviated))
                }
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)

            BlockBars(block: block)
                .frame(height: 64)

            PerforatedRule()
            VStack(spacing: Spacing.small) {
                ReceiptLine(label: "sessions", value: "\(summary.completed)/\(summary.planned)", spoken: "\(summary.completed) of \(summary.planned) done")
                ReceiptLine(label: "time", value: ProgressCopy.total(summary.activeSeconds), spoken: "\(Duration.seconds(summary.activeSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)))")
                if summary.hardSeconds >= 60 {
                    ReceiptLine(label: "hard time", value: ProgressCopy.total(summary.hardSeconds), spoken: "\(Duration.seconds(summary.hardSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)))")
                }
            }
            PerforatedRule()
            fitness(summary)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.large)
        .padding(.bottom, Spacing.large + Spacing.small)
        .background(KestaColor.surface, in: ReceiptPaper.receipt)
    }

    private func fitness(_ summary: BlockSummary) -> some View {
        VStack(spacing: Spacing.small) {
            ReceiptLine(label: "vo2 max at the start", value: ProgressCopy.vo2(summary.start.vo2Max))
            if let latest = summary.latest {
                ReceiptLine(label: "vo2 max now", value: ProgressCopy.vo2(latest.vo2Max))
                if let change = summary.change {
                    ReceiptLine(label: "change", value: ProgressCopy.change(change))
                }
            }
            ReceiptLine(label: "target", value: ProgressCopy.vo2(summary.target))
            Text(source(of: summary))
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Spacing.xSmall)
        }
    }

    /// Where the figures came from, so two that can't be compared aren't read as a change.
    private func source(of summary: BlockSummary) -> LocalizedStringResource {
        let start = String(localized: summary.start.source.rowLabel)
        guard let latest = summary.latest else {
            return "Start: \(start). Nothing measured since, so there's no change to show."
        }
        let now = String(localized: latest.source.rowLabel)
        return summary.change == nil
            ? "Start: \(start). Now: \(now). Measured differently, so not compared."
            : "Both measured the same way: \(now)."
    }

    /// The one sentence under the title: the change when there is one, else the work done.
    static func sentence(for summary: BlockSummary) -> LocalizedStringResource {
        if let change = summary.change, change >= FitnessHeadline.smallestChange, let latest = summary.latest {
            let now = ProgressCopy.vo2(latest.vo2Max), start = ProgressCopy.vo2(summary.start.vo2Max)
            return summary.reachedTarget
                ? "Your VO2 max went from \(start) to \(now), past the block's target."
                : "Your VO2 max went from \(start) to \(now)."
        }
        if summary.completed == summary.planned, summary.planned > 0 {
            return "You did every session the plan asked for."
        }
        return summary.completed == 0
            ? "The next one starts from where you are now."
            : "You did \(summary.completed) of \(summary.planned) sessions. All of it counts toward the next block."
    }
}

/// Every session of the block as one bar, grouped by week: as tall as its hardest effort, ink
/// when it was done, faint when it wasn't. The bars rise once.
private struct BlockBars: View {
    let block: TrainingBlock
    @State private var risen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: Spacing.xSmall) {
                ForEach(block.weeks) { week in
                    HStack(alignment: .bottom, spacing: 1) {
                        ForEach(week.sessions) { session in
                            UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                                .fill(session.status == .completed ? KestaColor.ink : KestaColor.inkFaint.opacity(0.4))
                                .frame(height: geometry.size.height * session.structure.peakEffort.profileHeight)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .scaleEffect(y: risen || reduceMotion ? 1 : 0.02, anchor: .bottom)
            .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.15).delay(0.1), value: risen)
        }
        .onAppear { risen = true }
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// A finished block with a session missed now and then, and tests at both ends.
@MainActor private func finishedBlock(measured: Bool) -> TrainingStore.Snapshot {
    let start = Calendar.current.date(byAdding: .day, value: -57, to: .now) ?? .now
    let profile = AthleteProfile(
        goal: .getFitter, modes: [.outdoorRun, .indoorBike], current: .matching(.intermediate), birthYear: 1990, sex: .female,
        weightKg: 62, heightCm: 168, availability: Availability(weekdays: Set(1...7), maxSessionMinutes: 60, sessionsPerWeek: 4), health: HealthScreen()
    )
    let first = FitnessEstimate(vo2Max: 41.2, source: .benchmark(.cooper12Minute), measuredAt: start)
    var block = RuleBasedPlanner().makeBlock(for: profile, fitness: first, startingOn: start).block
    block.weeks = Array(block.weeks.prefix(8))
    for week in block.weeks.indices {
        for index in block.weeks[week].sessions.indices where !(week + index).isMultiple(of: 5) {
            block.weeks[week].sessions[index].status = .completed
        }
    }
    var snapshot = TrainingStore.Snapshot(profile: profile, block: block, notes: [])
    let last = FitnessEstimate(vo2Max: 43.6, source: measured ? .benchmark(.cooper12Minute) : .appleHealth, measuredAt: .now)
    snapshot.fitnessHistory = [first, last]
    return snapshot
}

#Preview("Block receipt") {
    ScrollView { BlockReceipt(snapshot: finishedBlock(measured: true)) {}.padding() }
        .background(KestaColor.ground)
}

#Preview("Block receipt, not comparable, AX3") {
    ScrollView { BlockReceipt(snapshot: finishedBlock(measured: false)) {}.padding() }
        .background(KestaColor.ground)
        .dynamicTypeSize(.accessibility3)
}
#endif
