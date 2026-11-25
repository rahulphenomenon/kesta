import SwiftUI
import TrainingKit

// Small pieces shared by Today, Plan, Session detail and Settings.

/// A lowercase mono label over a group of rows: "coming up", "audio".
struct GroupLabel: View {
    let title: LocalizedStringResource
    var trailing: LocalizedStringResource?

    init(_ title: LocalizedStringResource, trailing: LocalizedStringResource? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.small)
            if let trailing {
                Text(trailing)
            }
        }
        .font(.unit)
        .foregroundStyle(KestaColor.inkMuted)
    }
}

/// A full-width hairline between rows.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(KestaColor.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A dotted rule, as printed on a receipt.
struct PerforatedRule: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .color(KestaColor.hairline), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
        .frame(height: 1)
        .accessibilityHidden(true)
    }
}

extension ReceiptPaper {
    @MainActor static var receipt: ReceiptPaper { ReceiptPaper(tooth: Spacing.small, radius: Radius.small) }
}

/// Receipt paper: a surface with a torn zigzag bottom edge.
nonisolated struct ReceiptPaper: Shape {
    /// The width of one tooth of the torn edge.
    let tooth: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            let bottom = rect.maxY - tooth / 2
            path.move(to: CGPoint(x: rect.minX, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            let count = max(Int((rect.width / tooth).rounded()), 1)
            let step = rect.width / CGFloat(count)
            for index in 0..<count {
                let x = rect.maxX - CGFloat(index) * step
                path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
                path.addLine(to: CGPoint(x: x - step, y: bottom))
            }
            path.closeSubpath()
        }
    }
}

/// A small block in an effort's grey at its height, beside the effort's word. Never colour alone.
struct EffortTag: View {
    let level: EffortLevel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(String(localized: level.name).lowercased())
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
            UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                .fill(level == .recovery ? KestaColor.inkFaint : level.color)
                .frame(width: 6, height: 14 * level.profileHeight)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 64, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}

/// A session's parts, one line each: how long, what, and how hard. With `details`, each line
/// also says how to run it.
struct StepBreakdown: View {
    let structure: SessionStructure
    var details = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let sections = SessionSection.sections(of: structure)
        VStack(spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                if index > 0 { PerforatedRule() }
                row(section)
            }
        }
    }

    private func row(_ section: SessionSection) -> some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        return AdaptiveRow(stacked: stacked) {
            Text(SessionCopy.duration(section.seconds))
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : 64, alignment: .leading)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(section.title)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if details {
                    Text(section.detail)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !stacked { Spacer(minLength: Spacing.small) }
            EffortTag(level: section.effort)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The one big number with its lowercase unit beside it: "38 min".
struct BigFigure: View {
    let value: String
    let unit: LocalizedStringResource
    var size: CGFloat = 72

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(value)
                .font(.display(size: size))
                .foregroundStyle(KestaColor.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit)
                .font(.numeral(.body))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The big minutes on the left, the session's peak effort on the right, sharing a baseline.
struct MinutesAndPeak: View {
    let minutes: Int
    let peak: EffortLevel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline) {
                BigFigure(value: "\(minutes)", unit: "min")
                Spacer(minLength: Spacing.medium)
                peakLabel(alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                BigFigure(value: "\(minutes)", unit: "min")
                peakLabel(alignment: .leading)
            }
        }
    }

    private func peakLabel(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Spacing.xxSmall) {
            Text(String(localized: peak.name).lowercased())
                .font(.numeral(.title3))
                .foregroundStyle(KestaColor.ink)
            Text("peak · \(String(localized: peak.rpeLabel).lowercased())")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Marks where a zoom navigation into this session starts. Skipped with Reduce Motion.
    func zoomSource(_ id: UUID, in namespace: Namespace.ID) -> some View {
        modifier(ZoomSource(id: id, namespace: namespace))
    }

    /// Opens with a zoom out of the session's source. A plain push with Reduce Motion.
    func zoomDestination(_ id: UUID, in namespace: Namespace.ID) -> some View {
        modifier(ZoomDestination(id: id, namespace: namespace))
    }
}

private struct ZoomSource: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.background(KestaColor.ground).clipShape(.rect(cornerRadius: Radius.small))
            }
        }
    }
}

private struct ZoomDestination: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        }
    }
}

/// A pressable card: sinks a little while held.
struct ReceiptPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Day and machine above a session title: "Today · Indoor bike".
struct SessionKicker: View {
    let session: PlannedSession

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: session.mode.symbol)
                .accessibilityHidden(true)
            Text("\(DayLabel.text(for: session.date)) · \(Text(session.mode.name))")
        }
        .font(.numeral(.subheadline))
        .foregroundStyle(KestaColor.inkMuted)
    }
}

#Preview("Components") {
    VStack(alignment: .leading, spacing: Spacing.xLarge) {
        GroupLabel("coming up", trailing: "4 sessions")
        BigFigure(value: "38", unit: "min")
        StepBreakdown(structure: SessionBuilder.norwegian4x4(reps: 4), details: true)
        ReceiptPaper.receipt.fill(KestaColor.surface).frame(height: 80)
    }
    .padding()
    .background(KestaColor.ground)
}

