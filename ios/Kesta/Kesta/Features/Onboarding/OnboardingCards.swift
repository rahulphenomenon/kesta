import CoachKit
import SwiftUI
import TrainingKit

// The rich messages Kai sends in onboarding: the picture of the approach, the Apple Health
// disclosure, and the finished plan.

/// The rounded, softly lit ground every card Kai sends sits on, like a photo in a thread.
private struct KaiCardBackground: ViewModifier {
    var glow: Bool
    /// In the thread, a card leaves the room bubbles' tails take.
    var inThread: Bool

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
            .padding(.leading, inThread ? ChatMetrics.tail : 0)
    }
}

extension View {
    fileprivate func kaiCard(glow: Bool = false, inThread: Bool = true) -> some View {
        modifier(KaiCardBackground(glow: glow, inThread: inThread))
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
                "Heart rate, and how fast it recovers",
                "VO2 max and resting heart rate",
                "Workouts from other apps, with their distances",
                "Date of birth, sex, height and weight",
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

/// What cloud coaching sends and what it doesn't, before the athlete answers. Google Gemini is
/// named, because that's where it goes.
struct CloudCoachingDisclosure: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Label {
                Text("Coaching from the cloud")
                    .font(.headline)
            } icon: {
                Image(systemName: "cloud")
            }
            .foregroundStyle(KestaColor.ink)
            .accessibilityAddTraits(.isHeader)

            DisclosureSection(title: "Sent to Google Gemini", items: [
                "Your goal, event, schedule and plan",
                "Summaries of your sessions, heart rate included",
                "Fitness results, including VO2 max from Apple Health if you connect it",
                "That a health answer limits your intensity, but not which one",
                "What you write or say to Kai, and the lines Kai speaks",
            ])
            DisclosureSection(title: "Never sent", items: [
                "Your name or exact location",
                "Your birth date, age, sex, height or weight",
            ])
            Text("Kept on this iPhone, Kai uses Apple's model here or Kesta's built-in rules, with shorter answers. You can change this in Settings.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The two answers, side by side in weight: neither is the one Kesta pushes.
struct CloudCoachingButtons: View {
    let answer: (_ allowed: Bool) -> Void

    var body: some View {
        VStack(spacing: Spacing.small) {
            Button("Allow") { answer(true) }
                .buttonStyle(.secondary)
            Button("Keep it on this iPhone") { answer(false) }
                .buttonStyle(.secondary)
        }
    }
}

/// The whole question on one card, for anyone who was never asked. It only reports the answer:
/// whoever shows it saves it in `Preferences.cloudCoaching`.
struct CloudCoachingChoice: View {
    let answer: (_ allowed: Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            CloudCoachingDisclosure()
            CloudCoachingButtons(answer: answer)
                .padding(.horizontal, Spacing.large)
                .padding(.bottom, Spacing.large)
        }
        .kaiCard(inThread: false)
    }
}

/// The disclosure as Kai sends it in onboarding, where the answers sit under the thread.
struct CloudCoachingCard: View {
    var body: some View {
        CloudCoachingDisclosure()
            .kaiCard()
    }
}

// MARK: - The plan

/// The finished plan, as Kai sends it: VO2 max now and the target, where the number came from,
/// a week by name (the first, with ‹ › to look ahead), and how the block builds.
struct PlanCard: View {
    let block: TrainingBlock
    /// False on a screen of its own, outside the conversation.
    var inThread = true
    @State private var shown = false
    /// The week shown, from 0.
    @State private var weekIndex = 0
    /// The last step was forward, so the new week slides in from the trailing side.
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            fitness
            Divider().overlay(KestaColor.hairline)
            if block.weeks.indices.contains(weekIndex) {
                weekSection(block.weeks[weekIndex])
            }
            Divider().overlay(KestaColor.hairline)
            HowItBuilds(weeks: block.weeks)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kaiCard(inThread: inThread)
        .onAppear { shown = true }
    }

    private func weekSection(_ week: PlanWeek) -> some View {
        let count = block.weeks.count
        return VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(alignment: .center, spacing: Spacing.small) {
                Text("Week \(weekIndex + 1) of \(count)")
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                    .contentTransition(.numericText(value: Double(weekIndex)))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.small)
                GlassEffectContainer(spacing: Spacing.small) {
                    HStack(spacing: Spacing.small) {
                        WeekStepButton(symbol: "chevron.left", label: "Previous week", isEnabled: weekIndex > 0) { step(-1) }
                        WeekStepButton(symbol: "chevron.right", label: "Next week", isEnabled: weekIndex < count - 1) { step(1) }
                    }
                }
            }
            // Only the week's sessions change; the rest of the card stays put.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(week.sessions.enumerated()), id: \.element.id) { index, session in
                    if index > 0 { Divider().overlay(KestaColor.hairline) }
                    PlanCardSessionRow(session: session)
                }
            }
            .id(weekIndex)
            .transition(weekTransition)
        }
        .sensoryFeedback(.selection, trigger: weekIndex)
    }

    private var weekTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let shift = Spacing.xLarge
        return .asymmetric(
            insertion: .offset(x: forward ? shift : -shift).combined(with: .opacity),
            removal: .offset(x: forward ? -shift : shift).combined(with: .opacity)
        )
    }

    private func step(_ delta: Int) {
        let next = weekIndex + delta
        guard block.weeks.indices.contains(next) else { return }
        forward = delta > 0
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.12)) {
            weekIndex = next
        }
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

/// A small round glass button that steps the plan card's week.
private struct WeekStepButton: View {
    let symbol: String
    let label: LocalizedStringResource
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(isEnabled ? KestaColor.ink : KestaColor.inkFaint)
                .frame(width: HitTarget.standard, height: HitTarget.standard)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .glassEffect(.regular.interactive(isEnabled), in: .circle)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(label))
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

#Preview("Cloud coaching") {
    ScrollView { CloudCoachingChoice { _ in }.padding() }
        .background(KestaColor.ground)
}

#Preview("Cloud coaching, AX3") {
    ScrollView { CloudCoachingChoice { _ in }.padding() }
        .background(KestaColor.ground)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Disclosure, AX3") {
    ScrollView {
        VStack(spacing: Spacing.large) {
            HealthInfoCard()
        }
        .padding()
    }
    .background(KestaColor.ground)
    .dynamicTypeSize(.accessibility3)
}
