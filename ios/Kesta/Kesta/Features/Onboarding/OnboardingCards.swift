import CoachKit
import SwiftUI
import TrainingKit

// The rich messages Kai sends in onboarding: the picture of the approach, the Apple Health and
// cloud coaching disclosures, and the finished plan.

/// The rounded, softly lit ground every card Kai sends sits on, like a photo in a thread.
private struct KaiCardBackground: ViewModifier {
    var glow: Bool

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    LinearGradient(colors: [KestaColor.raised, KestaColor.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if glow {
                        RadialGradient(colors: [KestaColor.signal.opacity(0.2), KestaColor.signal.opacity(0)], center: .topTrailing, startRadius: 0, endRadius: ChatMetrics.cardWidth * 0.75)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous)
                    .strokeBorder(KestaColor.ink.opacity(0.07), lineWidth: 1)
            }
            // Lines up with the bubbles' edge, past the room their tails take.
            .padding(.leading, ChatMetrics.tail)
    }
}

extension View {
    fileprivate func kaiCard(glow: Bool = false) -> some View {
        modifier(KaiCardBackground(glow: glow))
    }
}

// MARK: - The approach

/// The picture in Kai's opening: a stretch of training as bars, mostly low easy Zone 2 days
/// with a few tall intervals in the signal colour, and VO2 max rising over them. It draws itself
/// in once: the bars grow, the line follows, then the labels.
struct ApproachCard: View {
    @State private var grown = false
    @State private var lineDrawn = false
    @State private var labelled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Two weeks of sessions: height as a share of the tallest, and whether it's intervals.
    private static let bars: [(height: CGFloat, interval: Bool)] = [
        (0.3, false), (0.78, true), (0.34, false), (0.26, false), (0.84, true), (0.38, false), (0.3, false),
        (0.36, false), (0.9, true), (0.32, false), (0.4, false), (1, true), (0.34, false), (0.42, false),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            chart
                .frame(height: 148)
            VStack(alignment: .leading, spacing: Spacing.small) {
                legend(swatch: EffortLevel.easy.color, name: "Zone 2", detail: "most of your week")
                legend(swatch: KestaColor.signal, name: "Intervals", detail: "2 a week")
            }
            .opacity(labelled ? 1 : 0)
            .offset(y: labelled || reduceMotion ? 0 : Spacing.xSmall)
        }
        .padding(Spacing.large)
        // At accessibility sizes the picture takes the row, so its labels have room.
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : ChatMetrics.cardWidth, alignment: .leading)
        .kaiCard(glow: true)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text("A picture of the training: most days are easy Zone 2 sessions, two a week are intervals, and VO2 max rises over the weeks."))
        .onAppear(perform: reveal)
    }

    private var chart: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let barArea = size.height * 0.62
            ZStack(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: Spacing.xSmall + 1) {
                    ForEach(Array(Self.bars.enumerated()), id: \.offset) { index, bar in
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                            .fill(bar.interval
                                ? AnyShapeStyle(LinearGradient(colors: [KestaColor.signal, KestaColor.signal.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(EffortLevel.easy.color))
                            .frame(height: max(barArea * bar.height * (grown ? 1 : 0.04), 2))
                            .animation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.6, bounce: 0.3).delay(0.1 + Double(index) * 0.035), value: grown)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .bottom)

                RisingLine()
                    .trim(from: 0, to: lineDrawn ? 1 : 0)
                    .stroke(
                        LinearGradient(colors: [KestaColor.ink.opacity(0.25), KestaColor.ink], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: KestaColor.ground.opacity(0.8), radius: 3)

                // The line's end: where the plan takes your VO2 max.
                Circle()
                    .fill(KestaColor.ink)
                    .frame(width: 9, height: 9)
                    .background(Circle().fill(KestaColor.ink.opacity(0.18)).frame(width: 22, height: 22))
                    .position(RisingLine.end(in: size))
                    .scaleEffect(labelled ? 1 : 0.2, anchor: .center)
                    .opacity(labelled ? 1 : 0)

                Text("VO2 max ↑")
                    .font(.numeral(.caption, weight: .medium))
                    .foregroundStyle(KestaColor.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .opacity(labelled ? 1 : 0)
            }
            .frame(width: size.width, height: size.height)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func legend(swatch: Color, name: LocalizedStringResource, detail: LocalizedStringResource) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(swatch)
                .frame(width: 10, height: 10)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            Text("\(Text(name).foregroundStyle(KestaColor.ink)) · \(Text(detail))")
                .font(.footnote.weight(.medium))
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reveal() {
        guard !grown else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) {
                grown = true
                lineDrawn = true
                labelled = true
            }
            return
        }
        grown = true
        withAnimation(.easeInOut(duration: 1.1).delay(0.55)) { lineDrawn = true }
        withAnimation(.spring(duration: 0.5, bounce: 0.35).delay(1.5)) { labelled = true }
    }
}

/// VO2 max over the weeks: flat at first, then climbing, then easing as it nears the target.
nonisolated private struct RisingLine: Shape {
    static func point(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }

    static func end(in size: CGSize) -> CGPoint { point(0.97, 0.2, in: size) }

    func path(in rect: CGRect) -> Path {
        let size = rect.size
        var path = Path()
        path.move(to: Self.point(0.02, 0.62, in: size))
        path.addCurve(to: Self.point(0.5, 0.44, in: size), control1: Self.point(0.2, 0.62, in: size), control2: Self.point(0.34, 0.54, in: size))
        path.addCurve(to: Self.end(in: size), control1: Self.point(0.68, 0.32, in: size), control2: Self.point(0.82, 0.21, in: size))
        return path
    }
}

// MARK: - Disclosures

/// What Apple Health shares, said plainly, as a card Kai sends with the question.
struct HealthInfoCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Label {
                Text("Apple Health")
                    .font(.headline)
            } icon: {
                Image(systemName: "heart.text.square.fill")
            }
            .foregroundStyle(KestaColor.ink)
            .accessibilityAddTraits(.isHeader)

            DisclosureSection(title: "Kesta reads", items: [
                "Heart rate during sessions",
                "VO2 max",
                "Resting heart rate",
                "Age, sex, height and weight",
            ])
            DisclosureSection(title: "Kesta saves", items: ["Each session as a workout, with its route outdoors"])
            DisclosureSection(title: "Live heart rate", text: "Heart-rate AirPods or a Bluetooth heart-rate strap send it to Kesta through Apple Health. Without one, sessions coach you by effort.")
            Text("Apple Health asks what to share. You can change it any time in the Health app.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kaiCard()
    }
}

/// What cloud coaching sends, to whom, and what happens without it (App Store Review
/// Guideline 5.1.2(i)): a one-line summary, with every item behind "What's sent".
struct CloudDisclosureCard: View {
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Label {
                Text("Coaching from the cloud")
                    .font(.headline)
            } icon: {
                Image(systemName: "cloud")
            }
            .foregroundStyle(KestaColor.ink)
            .accessibilityAddTraits(.isHeader)

            Text("Your answers, your plan, summaries of finished sessions and the lines Kesta speaks go to Google, through Firebase.")
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                withAnimation(reduceMotion ? nil : .kesta) { expanded.toggle() }
            } label: {
                HStack(spacing: Spacing.xSmall) {
                    Text("What's sent")
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minHeight: HitTarget.standard)
                .contentShape(.rect)
            }
            .buttonStyle(PressableStyle())
            .accessibilityValue(expanded ? Text("Shown") : Text("Hidden"))

            if expanded {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    DisclosureSection(title: "Sent to Google, through Firebase", items: [
                        "Your answers here: goal, machines, schedule, age, sex, height, weight, fitness and the safety check",
                        "Your plan, and summaries of finished sessions: times, effort and heart rate",
                        "Lines Kesta speaks during sessions, to make the voice",
                    ])
                    DisclosureSection(title: "Without it", text: "Apple's on-device model writes your plan's shape and coaching notes, or Kesta's own words where this iPhone doesn't have Apple Intelligence. The iPhone's voice speaks.")
                }
                .transition(.opacity)
            }

            Text("Kesta never uses your data for ads or sells it. You can change this any time in Settings.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kaiCard()
    }
}

/// A titled part of a disclosure: short facts as a list, or a sentence.
private struct DisclosureSection: View {
    let title: LocalizedStringResource
    var items: [LocalizedStringResource] = []
    var text: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Circle()
                        .fill(KestaColor.inkFaint)
                        .frame(width: 5, height: 5)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                        .accessibilityHidden(true)
                    Text(item)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let text {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The plan

/// The finished plan, as Kai sends it: VO2 max now and the target, where the number came from,
/// the first week by name, and how the block builds.
struct PlanCard: View {
    let block: TrainingBlock
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            fitness
            Divider().overlay(KestaColor.hairline)
            if let firstWeek = block.weeks.first {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    Text("Your first week")
                        .font(.headline)
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(firstWeek.sessions.enumerated()), id: \.element.id) { index, session in
                        if index > 0 { Divider().overlay(KestaColor.hairline) }
                        PlanCardSessionRow(session: session)
                    }
                }
            }
            Divider().overlay(KestaColor.hairline)
            HowItBuilds(weeks: block.weeks)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kaiCard()
        .onAppear { shown = true }
    }

    private var fitness: some View {
        let now = block.startingFitness.vo2Max.formatted(.number.precision(.fractionLength(1)))
        let target = block.targetVO2Max.formatted(.number.precision(.fractionLength(1)))
        return VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your plan")
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Spacer(minLength: Spacing.small)
                Text("\(block.weeks.count) weeks")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Spacing.large) { figures }
                VStack(alignment: .leading, spacing: Spacing.medium) { figures }
            }
            Text(block.startingFitness.source.provenance)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Your plan, \(block.weeks.count) weeks. VO2 max now \(now). Target \(target)."))
        .accessibilityHint(Text(block.startingFitness.source.provenance))
    }

    @ViewBuilder private var figures: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            // Counts up to the real value once; the settled number is always the real one.
            CountingNumber(value: shown || reduceMotion ? block.startingFitness.vo2Max : 0)
                .font(.figure(.largeTitle))
                .foregroundStyle(KestaColor.ink)
                .lineLimit(1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.9).delay(0.2), value: shown)
            Text("vo2 max now")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        Image(systemName: "arrow.right")
            .font(.title3.weight(.medium))
            .foregroundStyle(KestaColor.inkMuted)
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text(block.targetVO2Max.formatted(.number.precision(.fractionLength(1))))
                .font(.figure(.largeTitle))
                .foregroundStyle(KestaColor.ink)
                .lineLimit(1)
            Text("target · week \(block.weeks.count)")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .opacity(shown || reduceMotion ? 1 : 0)
        .offset(x: shown || reduceMotion ? 0 : -Spacing.small)
        .animation(reduceMotion ? nil : .kesta.delay(0.9), value: shown)
    }
}

/// A session in the plan card: day, name, its shape and minutes, stacking at large sizes.
private struct PlanCardSessionRow: View {
    let session: PlannedSession
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        AdaptiveRow(stacked: stacked) {
            Text(session.date, format: .dateTime.weekday(.abbreviated))
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: stacked ? nil : Spacing.huge, alignment: .leading)
            Text(SessionCopy.name(for: session))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !stacked { Spacer(minLength: Spacing.small) }
            HStack(alignment: .center, spacing: Spacing.small) {
                StructureStrip(structure: session.structure)
                    .frame(width: ShapeSize.rowWidth * 0.75, height: ShapeSize.week)
                    .accessibilityHidden(true)
                Text("\(session.displayMinutes)′")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityLabel(Text("\(session.displayMinutes) minutes"))
            }
        }
        .padding(.vertical, Spacing.small)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text("up to \(session.structure.peakEffort.name)"))
    }
}

// MARK: - Previews

#Preview("Approach") {
    ApproachCard()
        .padding()
        .frame(maxHeight: .infinity)
        .background(KestaColor.ground)
}

#Preview("Disclosures, AX3") {
    ScrollView {
        VStack(spacing: Spacing.large) {
            HealthInfoCard()
            CloudDisclosureCard()
        }
        .padding()
    }
    .background(KestaColor.ground)
    .dynamicTypeSize(.accessibility3)
}
