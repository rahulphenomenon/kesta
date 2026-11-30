import SwiftUI
import TrainingKit

/// A plan change Kai proposed, attached under Kai's message like something sent with it: the
/// sessions it touches before and after, then Apply or Not now. Once applied, a calm
/// confirmation with Undo.
struct ChangeCard: View {
    let proposal: CoachProposal
    let canUndo: Bool
    let onApply: () -> Void
    let onNotNow: () -> Void
    let onUndo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The card's corner radius: large enough that its inner buttons, concentric with it,
    /// still read as rounded.
    private static let radius: CGFloat = Spacing.large + HitTarget.standard / 2

    /// Rows shown before "and N more", so a long change doesn't take over the thread.
    private let visibleRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            header
            VStack(spacing: 0) {
                ForEach(Array(proposal.changes.prefix(visibleRows).enumerated()), id: \.offset) { index, line in
                    if index > 0 { Hairline() }
                    CoachChangeRow(line: line, in: proposal.changes)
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
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: .rect(cornerRadius: Self.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(KestaColor.hairline)
        }
        // The buttons inside follow the card's corners, inset by its padding.
        .containerShape(.rect(cornerRadius: Self.radius, style: .continuous))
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
                let count = KaiLines.sessionCount(proposal.changes)
                if count > 1 {
                    Text("\(count) sessions")
                }
            }
            .font(.unit)
            .foregroundStyle(KestaColor.inkMuted)
            Text(KaiLines.changeTitle(proposal.changes, fallback: proposal.title))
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
            .buttonStyle(CardButtonStyle(prominent: true))
            .accessibilityHint(Text("Changes your plan. You can undo it."))
    }

    private var notNowButton: some View {
        Button("Not now", action: onNotNow)
            .buttonStyle(CardButtonStyle(prominent: false))
            .accessibilityHint(Text("Leaves your plan as it is"))
    }
}

/// A compact capsule for the actions inside a card in the thread: the signal colour for the
/// one that moves on, a raised capsule for the other.
private struct CardButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent ? KestaColor.ground : KestaColor.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.large)
            .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
            .background(prominent ? KestaColor.signal : KestaColor.raised, in: ConcentricRectangle(corners: .concentric(minimum: 12), isUniform: true))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(ConcentricRectangle(corners: .concentric(minimum: 12), isUniform: true))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// One changed session in Kai's card: the day, then the session before (struck through when
/// it changes or goes) and after, on one line each.
private struct CoachChangeRow: View {
    let line: ChangeLine
    let movedTo: Date?

    init(line: ChangeLine, in lines: [ChangeLine]) {
        self.line = line
        movedTo = KaiLines.moves(in: lines).first { $0.session.id == line.before?.id && line.after == nil }?.to
    }

    var body: some View {
        HStack(alignment: .center, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: 0) {
                Text(line.date, format: .dateTime.weekday(.abbreviated))
                Text(line.date, format: .dateTime.day().month(.abbreviated))
            }
            .font(.numeral(.footnote))
            .foregroundStyle(KestaColor.inkMuted)
            .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                if let before = line.before {
                    side(before, faded: true, struck: line.after == nil || line.kind == .changed)
                }
                if let after = line.after {
                    side(after, faded: false, struck: false)
                } else {
                    Group {
                        if let movedTo {
                            Text("moved to \(movedTo, format: .dateTime.weekday(.abbreviated).day())")
                        } else {
                            Text("skipped")
                        }
                    }
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
                    .padding(.leading, 20 + Spacing.small)
                }
            }
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    private func side(_ session: PlannedSession, faded: Bool, struck: Bool) -> some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: session.mode.symbol)
                .font(.footnote)
                .frame(width: 20)
                .accessibilityLabel(Text(session.mode.name))
            Text(SessionCopy.name(for: session))
                .font(.subheadline.weight(faded ? .regular : .semibold))
                .strikethrough(struck)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
            Spacer(minLength: Spacing.xSmall)
            StructureStrip(structure: session.structure)
                .frame(width: 36, height: ShapeSize.week)
                .accessibilityHidden(true)
            Text("\(session.displayMinutes)′")
                .font(.numeral(.footnote))
                .frame(minWidth: 26, alignment: .trailing)
        }
        .foregroundStyle(faded ? KestaColor.inkMuted : KestaColor.ink)
        .opacity(faded ? 0.7 : 1)
    }
}
