import CoachKit
import SessionKit
import SwiftUI
import TrainingKit

/// Talking to the coach mid-session: listening, a quick reply or typing, thinking, then the
/// reply and what changed. Shown as a sheet over the live screen; the session keeps running.
struct SessionCoachPanel: View {
    let model: LiveSessionModel
    let speech: SpeechInput
    /// Recent input levels for the waveform, oldest first.
    @State private var levels = Array(repeating: 0.0, count: CoachWaveform.barCount)

    var body: some View {
        let engine = model.engine
        SessionCoachContent(
            talk: model.coachTalk,
            transcript: speech.transcript,
            isPreparing: speech.state == .preparing,
            levels: levels,
            steps: engine.steps,
            current: engine.isFinished ? nil : engine.index,
            progress: engine.stepProgress,
            actions: .init(
                send: { model.sendSpeech() },
                listen: { model.listen() },
                typeInstead: { model.stopListening() },
                close: { model.closeCoach() },
                tell: { model.tellCoach($0) }
            )
        )
        .onChange(of: speech.level) { _, level in
            levels.removeFirst()
            levels.append(level)
        }
        .onChange(of: model.coachTalk) { _, talk in
            if talk != .listening { levels = Array(repeating: 0, count: CoachWaveform.barCount) }
            if case .replied(let exchange) = talk {
                AccessibilityNotification.Announcement(String(localized: "Coach: \(exchange.reply)")).post()
            }
        }
    }
}

/// The panel itself, driven by plain values so every state can be previewed.
struct SessionCoachContent: View {
    struct Actions {
        var send: () -> Void
        var listen: () -> Void
        var typeInstead: () -> Void
        var close: () -> Void
        var tell: (String) -> Void
    }

    let talk: LiveSessionModel.CoachTalk
    let transcript: String
    var isPreparing = false
    let levels: [Double]
    let steps: [SessionStep]
    let current: Int?
    let progress: Double
    let actions: Actions

    @State private var draft = ""
    @State private var wantsKeyboard = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            header
            Group {
                switch talk {
                case .idle:
                    EmptyView()
                case .listening:
                    listening
                case .composing(let note):
                    composing(note: note)
                case .thinking(let said):
                    thinking(said: said)
                case .replied(let exchange):
                    replied(exchange)
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: Spacing.small)))
        }
        .animation(reduceMotion ? .kestaFade : .kesta, value: stage)
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(KestaColor.ink)
    }

    /// Which state is showing, for animating between them (not every transcript change).
    private var stage: Int {
        switch talk {
        case .idle: 0
        case .listening: 1
        case .composing: 2
        case .thinking: 3
        case .replied: 4
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.medium) {
            Text("Coach")
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(stateLabel)
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                .contentTransition(.opacity)
            Spacer(minLength: Spacing.small)
            if talk == .listening {
                Button("Type instead") {
                    wantsKeyboard = true
                    actions.typeInstead()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minHeight: HitTarget.session)
                .contentShape(.rect)
            }
            Button(action: actions.close) {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .frame(width: HitTarget.standard + Spacing.small, height: HitTarget.standard + Spacing.small)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("Close coach"))
        }
    }

    private var stateLabel: LocalizedStringResource {
        switch talk {
        case .idle, .composing: ""
        case .listening: isPreparing ? "starting" : "listening"
        case .thinking: "thinking"
        case .replied: "replied"
        }
    }

    // MARK: - Listening

    private var listening: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            CoachWaveform(levels: levels, active: !isPreparing)
                .frame(height: ShapeSize.card - Spacing.small)
            Text(transcript.isEmpty ? String(localized: "Say how it's going.") : transcript)
                .font(.title.weight(.semibold))
                .foregroundStyle(transcript.isEmpty ? KestaColor.inkFaint : KestaColor.ink)
                .lineLimit(4)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: ShapeSize.card, alignment: .topLeading)
                .contentTransition(.opacity)
                .accessibilityLabel(transcript.isEmpty ? Text("Listening. Say how it's going.") : Text("You said: \(transcript)"))
                .accessibilityAddTraits(.updatesFrequently)
            QuickReplies(tell: actions.tell)
            HStack(spacing: Spacing.medium) {
                Button("Cancel", action: actions.close)
                    .buttonStyle(.secondary)
                    .frame(minHeight: HitTarget.session)
                Button(action: actions.send) {
                    Label("Send", systemImage: "arrow.up")
                        .frame(minHeight: HitTarget.session - Spacing.small)
                }
                .buttonStyle(.primary)
                .disabled(transcript.isEmpty)
                .accessibilityHint(Text("Sends what you said to your coach. It also sends after a short pause."))
            }
        }
    }

    // MARK: - Composing

    private func composing(note: LiveSessionModel.ComposeNote?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            if let note {
                Text(noteText(note))
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            QuickReplies(tell: actions.tell)
            HStack(alignment: .bottom, spacing: Spacing.medium) {
                TextField("Tell your coach", text: $draft, axis: .vertical)
                    .font(.title3)
                    .foregroundStyle(KestaColor.ink)
                    .lineLimit(1...3)
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit(sendDraft)
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.medium)
                    .frame(minHeight: HitTarget.session)
                    .background(KestaColor.raised, in: .rect(cornerRadius: Radius.card))
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, canListen(note) {
                    roundButton(symbol: "mic.fill", label: "Speak instead", prominent: false, action: actions.listen)
                } else {
                    let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    roundButton(symbol: "arrow.up", label: "Send", prominent: !empty, action: sendDraft)
                        .disabled(empty)
                }
            }
        }
        .onAppear {
            if wantsKeyboard {
                typing = true
                wantsKeyboard = false
            }
        }
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        typing = false
        draft = ""
        actions.tell(text)
    }

    private func canListen(_ note: LiveSessionModel.ComposeNote?) -> Bool {
        switch note {
        case .unavailable(.microphoneDenied)?, .unavailable(.unsupported)?: false
        default: true
        }
    }

    private func noteText(_ note: LiveSessionModel.ComposeNote) -> LocalizedStringResource {
        switch note {
        case .heardNothing: "Didn't catch that. Try again, pick one, or type."
        case .unavailable(.microphoneDenied): "The microphone is off for Kesta. Turn it on in Settings, or pick one or type."
        case .unavailable(.unsupported): "Speaking to the coach isn't available on this iPhone. Pick one or type."
        case .unavailable(.modelUnavailable): "Speech needs a one-time download first. Connect to the internet, or pick one or type."
        case .unavailable(.audioUnavailable): "The microphone is busy. Try again, pick one, or type."
        }
    }

    private func roundButton(symbol: String, label: LocalizedStringResource, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(prominent ? KestaColor.ground : KestaColor.ink)
                .frame(width: HitTarget.session, height: HitTarget.session)
                .background(prominent ? KestaColor.signal : KestaColor.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(Text(label))
    }

    // MARK: - Thinking

    private func thinking(said: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            SaidLine(text: said)
            HStack(spacing: Spacing.medium) {
                ThinkingDots()
                Text("Thinking it over")
                    .font(.headline)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .frame(minHeight: HitTarget.session)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Your coach is thinking"))
        }
    }

    // MARK: - Reply

    private func replied(_ exchange: LiveSessionModel.CoachExchange) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            SaidLine(text: exchange.said)
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(exchange.reply)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                SourceBadge(source: exchange.source)
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: Spacing.medium) {
                ChangeSummary(change: exchange.change)
                StructureStrip(steps: steps, current: current, currentProgress: progress)
                    .frame(height: ShapeSize.row * 2)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.large)
            .background(KestaColor.raised, in: .rect(cornerRadius: Radius.card))

            Button("Done", action: actions.close)
                .buttonStyle(.secondary)
                .frame(minHeight: HitTarget.session)
        }
    }
}

/// The four things athletes say most, one tap each. Each sends its words to the coach.
private struct QuickReplies: View {
    let tell: (String) -> Void

    private var replies: [String] {
        [
            String(localized: "Too hard"),
            String(localized: "Slept badly"),
            String(localized: "Something hurts"),
            String(localized: "Feeling great"),
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.small), GridItem(.flexible(), spacing: Spacing.small)], spacing: Spacing.small) {
            ForEach(replies, id: \.self) { reply in
                Button {
                    tell(reply)
                } label: {
                    Text(reply)
                        .font(.headline)
                        .foregroundStyle(KestaColor.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.small)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.session)
                        .background(KestaColor.raised, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(PressScale())
                .accessibilityHint(Text("Tells your coach"))
            }
        }
    }
}

/// What the athlete said, quoted small above the coach's answer.
private struct SaidLine: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            Capsule()
                .fill(KestaColor.hairline)
                .frame(width: 2)
            Text(text)
                .font(.title3)
                .foregroundStyle(KestaColor.inkMuted)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("You said: \(text)"))
    }
}

/// What the reply did to the rest of the session, in one line. Neutral: the live step in the
/// shape below already carries the signal colour.
private struct ChangeSummary: View {
    let change: AdaptationChange?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: change == nil ? "equal" : "arrow.turn.down.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(change == nil ? KestaColor.inkMuted : KestaColor.ink)
                .accessibilityHidden(true)
            Text(change?.summary ?? "No change to the session")
                .font(.numeral(.headline, weight: .medium))
                .foregroundStyle(change == nil ? KestaColor.inkMuted : KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The microphone's level as a row of bars, newest on the right, in the signal colour while live.
struct CoachWaveform: View {
    static let barCount = 32
    let levels: [Double]
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let gap = Spacing.xSmall
            let width = max((proxy.size.width - gap * CGFloat(levels.count - 1)) / CGFloat(levels.count), 1)
            HStack(alignment: .center, spacing: gap) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(active ? KestaColor.signal : KestaColor.inkFaint)
                        .frame(width: width, height: max(width, proxy.size.height * levels[index]))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: levels)
        .accessibilityHidden(true)
    }
}

/// Three dots breathing in turn while the coach thinks. Still with Reduce Motion.
private struct ThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForEach(0..<3, id: \.self) { index in
                if reduceMotion {
                    dot
                } else {
                    dot.phaseAnimator([0.25, 1]) { view, opacity in
                        view.opacity(opacity)
                    } animation: { _ in
                        .easeInOut(duration: 0.7).delay(Double(index) * 0.2)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var dot: some View {
        Circle()
            .fill(KestaColor.ink)
            .frame(width: Spacing.small + Spacing.xSmall, height: Spacing.small + Spacing.xSmall)
    }
}

extension AdaptationChange {
    /// What the change does to the rest of the session, in a few words.
    var summary: LocalizedStringResource {
        switch self {
        case .shortenReps(let percent): "Remaining reps \(percent)% shorter"
        case .extendRecovery(let seconds): "\(seconds) s more rest between reps"
        case .easeEffort: "Remaining reps one level easier"
        case .dropReps(let count): count == 1 ? "One rep fewer" : "\(count) fewer reps"
        case .coolDownNow: "Straight to the cool-down"
        }
    }
}

// MARK: - Previews

private extension SessionCoachContent.Actions {
    static let preview = Self(send: {}, listen: {}, typeInstead: {}, close: {}, tell: { _ in })
}

private let previewSteps = SessionEngine(structure: SessionBuilder.norwegian4x4(reps: 4)).steps

private func previewPanel(_ talk: LiveSessionModel.CoachTalk, transcript: String = "", levels: [Double]? = nil, steps: [SessionStep] = previewSteps) -> some View {
    SessionCoachContent(
        talk: talk,
        transcript: transcript,
        levels: levels ?? (0..<CoachWaveform.barCount).map { 0.15 + 0.6 * abs(sin(Double($0) * 0.45)) },
        steps: steps,
        current: 3,
        progress: 0.3,
        actions: .preview
    )
    .background(KestaColor.surface)
    .preferredColorScheme(.dark)
}

/// Asks `FakeCoach` what it says to `text` on rep two of a 4×4, then shows the reply.
private struct FakeCoachReply: View {
    let text: String
    @State private var talk: LiveSessionModel.CoachTalk = .idle
    @State private var steps = previewSteps

    var body: some View {
        previewPanel(talk, steps: steps)
            .task {
                talk = .thinking(said: text)
                let request = MidSessionRequest(text: text, archetype: .norwegian4x4, mode: .treadmill, steps: previewSteps, currentIndex: 3, canAdapt: true)
                let result = await FakeCoach(latency: .seconds(1)).respondMidSession(request)
                let response = result.value
                if let change = response.change { steps = TrainingRules.apply(change, to: previewSteps, after: 3) }
                talk = .replied(.init(said: text, reply: response.line, source: result.source, change: response.change))
            }
    }
}

#Preview("Listening") {
    previewPanel(.listening, transcript: "I didn't sleep well last night and I'm feeling it")
}

#Preview("Listening, no words yet") {
    previewPanel(.listening, levels: Array(repeating: 0.05, count: CoachWaveform.barCount))
}

#Preview("Typing") {
    previewPanel(.composing(note: nil))
}

#Preview("Heard nothing") {
    previewPanel(.composing(note: .heardNothing))
}

#Preview("Microphone off") {
    previewPanel(.composing(note: .unavailable(.microphoneDenied)))
}

#Preview("Thinking") {
    previewPanel(.thinking(said: "My old knee injury is flaring up"))
}

#Preview("Reply, slept badly") {
    FakeCoachReply(text: "I didn't sleep well last night and I'm feeling it")
}

#Preview("Reply, knee") {
    FakeCoachReply(text: "My old knee injury is flaring up")
}

#Preview("Reply, no change") {
    FakeCoachReply(text: "Feeling great")
}

#Preview("Reply, accessibility size") {
    FakeCoachReply(text: "I didn't sleep well last night")
        .dynamicTypeSize(.accessibility2)
}
