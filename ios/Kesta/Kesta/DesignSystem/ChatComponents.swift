import SwiftUI

// The pieces of a conversation with Coach Kai, shared by onboarding and the Coach tab: the
// header, the bubbles, the typing indicator and the composer. They read like Messages in dark
// mode: Kai on the left in the surface colour, the athlete on the right a step lighter, in the
// raised colour with a hairline, consecutive bubbles grouped with a tail on the last one only.
// The signal colour stays for the one action that moves on.

/// Who a message is from.
nonisolated enum ChatSide: Equatable, Sendable {
    case coach
    case athlete

    @MainActor var fill: Color {
        switch self {
        case .coach: KestaColor.surface
        case .athlete: KestaColor.raised
        }
    }

    @MainActor var ink: Color {
        switch self {
        case .coach, .athlete: KestaColor.ink
        }
    }

    var alignment: HorizontalAlignment {
        self == .coach ? .leading : .trailing
    }
}

/// Measurements of the conversation. Tokens, so feature code never repeats a raw number.
enum ChatMetrics {
    /// A bubble's corner radius.
    nonisolated static let bubbleRadius: CGFloat = 19
    /// How far a tail reaches past its bubble. Every bubble leaves this room on its tail side,
    /// with a tail or without, so a group's edges line up.
    nonisolated static let tail: CGFloat = 7
    /// Between bubbles in one group.
    static let groupGap: CGFloat = 3
    /// Between one speaker's group and the next.
    static let turnGap: CGFloat = Spacing.medium
    /// The room a bubble always leaves on the other speaker's side.
    static let otherSideMargin: CGFloat = 52
    /// Kai's picture in the header.
    static let avatar: CGFloat = 52
    /// The side margin of the thread, a little tighter than a screen's, as in Messages.
    static let threadMargin: CGFloat = Spacing.medium
    /// The widest a picture or a rich card gets, so it reads as something Kai sent.
    static let cardWidth: CGFloat = 300
    /// The composer's height on one line.
    static let composerHeight: CGFloat = HitTarget.standard + Spacing.small
    /// The send button's circle.
    static let sendButton: CGFloat = 34
}

extension Animation {
    /// A message springing into the thread.
    static let chatMessage = Animation.spring(duration: 0.42, bounce: 0.22)
    /// The same, with Reduce Motion: a fade.
    static let chatFade = Animation.easeOut(duration: 0.25)

    static func chat(reduceMotion: Bool) -> Animation {
        reduceMotion ? .chatFade : .chatMessage
    }
}

extension AnyTransition {
    /// A message arriving: it grows from its tail's corner. A fade with Reduce Motion.
    static func chatMessage(_ side: ChatSide, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let anchor: UnitPoint = side == .coach ? .bottomLeading : .bottomTrailing
        return .asymmetric(
            insertion: .scale(scale: 0.55, anchor: anchor).combined(with: .opacity).combined(with: .offset(y: Spacing.small)),
            removal: .opacity
        )
    }
}

// MARK: - Bubbles

/// A bubble's outline: a rounded rectangle and, on the last bubble of a group, a tail that
/// sweeps out of its bottom corner on the speaker's side.
nonisolated struct BubbleShape: Shape {
    var side: ChatSide
    var hasTail: Bool

    func path(in rect: CGRect) -> Path {
        let tail = ChatMetrics.tail
        let width = rect.width - tail
        let height = rect.height
        let radius = min(ChatMetrics.bubbleRadius, height / 2)
        // Drawn for the athlete, with the tail at the bottom right; mirrored for Kai.
        var path = Path(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerRadius: radius, style: .continuous)
        if hasTail {
            // A horn that leaves the bubble's side, flares down and out to a point, and curves
            // back under into the bottom edge, joined to the bubble as one outline.
            var horn = Path()
            horn.move(to: CGPoint(x: width, y: max(radius * 0.6, height - radius * 0.85)))
            horn.addCurve(
                to: CGPoint(x: width + tail, y: height),
                control1: CGPoint(x: width, y: height - radius * 0.3),
                control2: CGPoint(x: width + tail * 0.35, y: height - 0.4)
            )
            horn.addCurve(
                to: CGPoint(x: width - radius * 0.5, y: height - radius * 0.13),
                control1: CGPoint(x: width + 1, y: height + 0.3),
                control2: CGPoint(x: width - radius * 0.25, y: height - radius * 0.04)
            )
            horn.addLine(to: CGPoint(x: width - radius * 0.8, y: height - radius * 0.6))
            horn.closeSubpath()
            path = path.union(horn)
        }
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        if side == .coach {
            transform = transform.translatedBy(x: rect.width, y: 0).scaledBy(x: -1, y: 1)
        }
        return path.applying(transform)
    }
}

/// One message bubble: text in the speaker's colours, with room for a tail on their side.
struct ChatBubble: View {
    let text: AttributedString
    let side: ChatSide
    var hasTail = true

    init(_ text: String, side: ChatSide, hasTail: Bool = true) {
        self.text = AttributedString(text)
        self.side = side
        self.hasTail = hasTail
    }

    init(attributed text: AttributedString, side: ChatSide, hasTail: Bool = true) {
        self.text = text
        self.side = side
        self.hasTail = hasTail
    }

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(side.ink)
            .tint(side.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.medium)
            .padding(side == .coach ? .leading : .trailing, ChatMetrics.tail)
            .background(side.fill, in: BubbleShape(side: side, hasTail: hasTail))
            .overlay {
                if side == .athlete {
                    BubbleShape(side: side, hasTail: hasTail)
                        .stroke(KestaColor.ink.opacity(0.08), lineWidth: 1)
                }
            }
            .contentShape(BubbleShape(side: side, hasTail: hasTail))
    }
}

/// Places a message on its speaker's side, always leaving room on the other.
struct ChatRow<Content: View>: View {
    let side: ChatSide
    @ViewBuilder let content: Content

    init(_ side: ChatSide, @ViewBuilder content: () -> Content) {
        self.side = side
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) {
            if side == .athlete { Spacer(minLength: ChatMetrics.otherSideMargin) }
            content
            if side == .coach { Spacer(minLength: ChatMetrics.otherSideMargin) }
        }
    }
}

/// Where a message sits in its speaker's run of messages.
struct ChatGroupPosition: Equatable {
    var isFirst: Bool
    var isLast: Bool

    /// The space above a message: tight inside a group, wider between speakers.
    var topGap: CGFloat { isFirst ? ChatMetrics.turnGap : ChatMetrics.groupGap }

    /// The position of each message in `sides`, grouping consecutive messages from one speaker.
    static func positions(for sides: [ChatSide]) -> [ChatGroupPosition] {
        sides.indices.map { index in
            ChatGroupPosition(
                isFirst: index == 0 || sides[index - 1] != sides[index],
                isLast: index == sides.count - 1 || sides[index + 1] != sides[index]
            )
        }
    }
}

// MARK: - Typing

/// Three dots in a bubble while Kai is writing. They rise and fall in a wave; with Reduce
/// Motion they only brighten in turn.
struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let dot: CGFloat = 8

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: Spacing.xSmall) {
                ForEach(0..<3, id: \.self) { index in
                    let wave = Self.wave(time: time, index: index)
                    Circle()
                        .fill(KestaColor.inkMuted)
                        .frame(width: dot, height: dot)
                        .opacity(0.35 + 0.65 * wave)
                        .offset(y: reduceMotion ? 0 : -2.5 * wave)
                }
            }
        }
        .padding(.vertical, Spacing.medium + Spacing.xxSmall)
        .padding(.horizontal, Spacing.medium + Spacing.xxSmall)
        .padding(.leading, ChatMetrics.tail)
        .background(ChatSide.coach.fill, in: BubbleShape(side: .coach, hasTail: true))
        .accessibilityElement()
        .accessibilityLabel(Text("Coach Kai is typing"))
    }

    /// 0...1 for one dot: a short pulse that travels left to right, then rests.
    private static func wave(time: TimeInterval, index: Int) -> Double {
        let period = 1.3
        let phase = (time / period - Double(index) * 0.16).truncatingRemainder(dividingBy: 1)
        let local = phase < 0 ? phase + 1 : phase
        guard local < 0.5 else { return 0 }
        return sin(local / 0.5 * .pi)
    }
}

// MARK: - Header

/// The top of a conversation, like a Messages thread: Kai's picture centred with the name under
/// it on glass, and room for a control on either side.
struct ChatHeader<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    init(@ViewBuilder leading: () -> Leading = { EmptyView() }, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Both sides keep their width when empty, so Kai stays centred.
            Color.clear
                .frame(width: HitTarget.standard, height: HitTarget.standard)
                .overlay { leading }
            Spacer(minLength: Spacing.small)
            VStack(spacing: Spacing.xSmall) {
                CoachAvatar(size: ChatMetrics.avatar)
                Text("Coach Kai")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .lineLimit(1)
                    .padding(.horizontal, Spacing.medium)
                    .padding(.vertical, Spacing.xSmall)
                    .glassEffect(.regular, in: .capsule)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Coach Kai"))
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.small)
            Color.clear
                .frame(width: HitTarget.standard, height: HitTarget.standard)
                .overlay { trailing }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.bottom, Spacing.small)
        .frame(maxWidth: .infinity)
        // A band of the ground behind the header, up under the status bar and fading out below
        // it, so messages scroll away beneath Kai cleanly instead of running through the name.
        .background {
            LinearGradient(
                stops: [
                    .init(color: KestaColor.ground, location: 0),
                    .init(color: KestaColor.ground, location: 0.8),
                    .init(color: KestaColor.ground.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .padding(.bottom, -Spacing.xLarge)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        // The header is chrome: it stays compact at the largest text sizes.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Kai's picture: the app's mark in a circle.
struct CoachAvatar: View {
    var size: CGFloat

    var body: some View {
        // Kai's face on an iMessage-style contact circle: a warm peach-to-coral gradient, lighter
        // at the top, so the bear reads on the dark ground and ties to the brand red.
        Image("CoachAvatar")
            .resizable()
            .scaledToFit()
            .padding(size * 0.1)
            .offset(y: size * 0.03)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.80, blue: 0.68), Color(red: 1.0, green: 0.50, blue: 0.45)],
                    startPoint: .top, endPoint: .bottom
                ),
                in: .circle
            )
            .clipShape(.circle)
            .overlay(Circle().strokeBorder(KestaColor.ink.opacity(0.08), lineWidth: 1))
            .shadow(color: KestaColor.ground.opacity(0.6), radius: Spacing.small, y: Spacing.xxSmall)
            .accessibilityHidden(true)
    }
}

/// A round glass button for the header's sides.
struct ChatHeaderButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(.body.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .frame(width: HitTarget.standard, height: HitTarget.standard)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .glassEffect(.regular.interactive(), in: .circle)
    }
}

/// The day and time over the start of a conversation: "today · 09:41".
struct ChatTimestamp: View {
    let date: Date

    var body: some View {
        Text(label)
            .font(.unit)
            .foregroundStyle(KestaColor.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.medium)
            .accessibilityAddTraits(.isHeader)
    }

    private var label: String {
        let time = date.formatted(.dateTime.hour().minute())
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = String(localized: "today")
        } else if calendar.isDateInYesterday(date) {
            day = String(localized: "yesterday")
        } else {
            day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).lowercased()
        }
        return "\(day) · \(time)"
    }
}

// MARK: - Composer

/// The message field's glass capsule: the field or fields, any extra buttons, then send.
struct ChatComposer<Field: View, Accessory: View>: View {
    let canSend: Bool
    let sendLabel: LocalizedStringResource
    let onSend: () -> Void
    @ViewBuilder var field: Field
    @ViewBuilder var accessory: Accessory

    init(canSend: Bool, sendLabel: LocalizedStringResource = "Send", onSend: @escaping () -> Void, @ViewBuilder field: () -> Field, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.canSend = canSend
        self.sendLabel = sendLabel
        self.onSend = onSend
        self.field = field()
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            field
                .padding(.leading, Spacing.large)
                .frame(maxWidth: .infinity, minHeight: ChatMetrics.composerHeight, alignment: .leading)
            accessory
            ChatSendButton(isEnabled: canSend, label: sendLabel, action: onSend)
        }
        .padding(.trailing, Spacing.xxSmall)
        .glassEffect(.regular, in: .rect(cornerRadius: ChatMetrics.composerHeight / 2))
    }
}

/// Send: a ground-coloured arrow in an ink circle, faint until there's something to send.
struct ChatSendButton: View {
    let isEnabled: Bool
    var label: LocalizedStringResource = "Send"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(KestaColor.ground)
                .frame(width: ChatMetrics.sendButton, height: ChatMetrics.sendButton)
                .background(isEnabled ? KestaColor.ink : KestaColor.inkFaint, in: .circle)
                .frame(width: ChatMetrics.composerHeight, height: ChatMetrics.composerHeight)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
        .animation(.kestaFade, value: isEnabled)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Previews

#Preview("Bubbles") {
    let sides: [ChatSide] = [.coach, .coach, .athlete, .coach]
    let texts = [
        "Welcome to Kesta! I'm Coach Kai.",
        "I'll help you level up your cardio fitness.",
        "Let's go",
        "First, what do you want from training?",
    ]
    let positions = ChatGroupPosition.positions(for: sides)
    VStack(spacing: 0) {
        ChatHeader {
            ChatHeaderButton(action: {}) { Image(systemName: "chevron.left") }
        }
        ChatTimestamp(date: .now)
        ForEach(sides.indices, id: \.self) { index in
            ChatRow(sides[index]) {
                ChatBubble(texts[index], side: sides[index], hasTail: positions[index].isLast)
            }
            .padding(.top, positions[index].topGap)
        }
        ChatRow(.coach) { TypingIndicator() }
            .padding(.top, ChatMetrics.turnGap)
        Spacer()
        ChatComposer(canSend: true, onSend: {}) {
            Text(verbatim: "1990")
        }
    }
    .padding(.horizontal, ChatMetrics.threadMargin)
    .background(KestaColor.ground)
}

#Preview("Bubbles, AX3") {
    VStack(spacing: ChatMetrics.groupGap) {
        ChatRow(.coach) { ChatBubble("I'll help you level up your cardio fitness by raising your VO2 max.", side: .coach, hasTail: false) }
        ChatRow(.coach) { ChatBubble("Ready to get started?", side: .coach) }
        ChatRow(.athlete) { ChatBubble("Let's go", side: .athlete) }
            .padding(.top, ChatMetrics.turnGap)
    }
    .padding(.horizontal, ChatMetrics.threadMargin)
    .frame(maxHeight: .infinity)
    .background(KestaColor.ground)
    .dynamicTypeSize(.accessibility3)
}
