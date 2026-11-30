import SwiftUI
import TrainingKit

/// A plan change the coach proposed, in the thread: the sessions it touches before and after,
/// then Apply or Not now. Once applied, a calm confirmation with Undo.
struct ChangeCard: View {
    let proposal: CoachProposal
    let canUndo: Bool
    let onApply: () -> Void
    let onNotNow: () -> Void
    let onUndo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Rows shown before "and N more", so a long change doesn't take over the thread.
    private let visibleRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            header
            VStack(spacing: 0) {
                ForEach(Array(proposal.changes.prefix(visibleRows).enumerated()), id: \.offset) { index, line in
                    if index > 0 { Hairline() }
                    ChangeRow(line: line, in: proposal.changes)
                }
            }
            .opacity(isSettledWithoutChange ? 0.5 : 1)
            if proposal.changes.count > visibleRows {
                Text("And \(proposal.changes.count - visibleRows) more later in the block.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            footer
                .padding(.top, Spacing.xSmall)
        }
        .card()
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(proposal.state == .pending ? KestaColor.hairline : .clear)
        }
        .animation(reduceMotion ? nil : .kesta, value: proposal.state)
    }

    private var isSettledWithoutChange: Bool {
        switch proposal.state {
        case .dismissed, .expired: true
        case .pending, .applied: false
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text("plan change")
                Spacer(minLength: Spacing.small)
                Text(proposal.changes.count == 1 ? "1 session" : "\(proposal.changes.count) sessions")
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)
            Text(proposal.title)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var footer: some View {
        switch proposal.state {
        case .pending:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.small) { notNowButton; applyButton }
                VStack(spacing: Spacing.small) { applyButton; notNowButton }
            }
            .transition(.opacity)
        case .applied:
            HStack(spacing: Spacing.medium) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityHidden(true)
                Text("Applied. Your plan is updated.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.small)
                if canUndo {
                    Button("Undo", action: onUndo)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .frame(minWidth: HitTarget.standard, minHeight: HitTarget.standard)
                        .contentShape(.rect)
                        .accessibilityHint(Text("Puts your plan back as it was"))
                }
            }
            .transition(.opacity)
        case .dismissed:
            HStack(spacing: Spacing.medium) {
                Text("Not applied. Your plan is as it was.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.small)
                Button("Apply", action: onApply)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .frame(minWidth: HitTarget.standard, minHeight: HitTarget.standard)
                    .contentShape(.rect)
            }
            .transition(.opacity)
        case .expired(let reason):
            Text("This no longer fits your plan. \(reason)")
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
        }
    }

    private var applyButton: some View {
        Button("Apply", action: onApply)
            .buttonStyle(.primary)
            .accessibilityHint(Text("Changes your plan. You can undo it."))
    }

    private var notNowButton: some View {
        Button("Not now", action: onNotNow)
            .buttonStyle(.secondary)
            .accessibilityHint(Text("Leaves your plan as it is"))
    }
}
