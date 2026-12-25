import CoachKit
import SwiftUI
import TrainingKit

/// The Coach tab: one long conversation with Coach Kai, like a Messages thread. Kai's messages
/// sit on the left, the athlete's on the right a step lighter, and a plan change arrives
/// as a card under Kai's message, to apply with one tap.
struct CoachView: View {
    @Bindable var model: CoachModel
    /// Bumped to scroll to the newest message.
    @State private var scrollRequest = 0
    @State private var confirmingClear = false
    @FocusState private var composing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.days) { day in
                        ChatTimestamp(date: day.messages.first?.date ?? day.day)
                        let positions = ChatGroupPosition.positions(for: day.messages.map(\.side))
                        ForEach(Array(day.messages.enumerated()), id: \.element.id) { index, message in
                            MessageRow(message: message, hasTail: positions[index].isLast, model: model)
                                .padding(.top, index == 0 ? 0 : positions[index].topGap)
                                .transition(.chatMessage(message.side, reduceMotion: reduceMotion))
                        }
                    }
                    // Asked in onboarding; a plan from before then, or from another iPhone, never was.
                    if let environment, environment.preferences.cloudCoaching == nil {
                        CloudCoachingChoice { allowed in
                            environment.answerCloudCoaching(allowed, from: .coach)
                        }
                        .padding(.top, ChatMetrics.turnGap)
                        .transition(.opacity)
                    }
                    if model.showsSuggestions {
                        CoachSuggestions(suggestions: model.suggestions) { model.send($0) }
                            .padding(.top, ChatMetrics.turnGap + Spacing.small)
                            .transition(.opacity)
                    }
                    if model.isAnalyzing {
                        ThinkingLine(activity: nil, label: "Analyzing your workout…")
                            .padding(.top, ChatMetrics.groupGap)
                            .transition(.chatMessage(.coach, reduceMotion: reduceMotion))
                    } else if model.isWorking {
                        ThinkingLine(activity: model.activity)
                            .padding(.top, model.messages.last?.speaker == .coach ? ChatMetrics.groupGap : ChatMetrics.turnGap)
                            .transition(.chatMessage(.coach, reduceMotion: reduceMotion))
                    }
                    Color.clear
                        .frame(height: Spacing.large)
                        .id(Self.end)
                }
                .padding(.horizontal, ChatMetrics.threadMargin)
            }
            .onChange(of: scrollRequest) {
                withAnimation(reduceMotion ? nil : .kesta) { proxy.scrollTo(Self.end, anchor: .bottom) }
            }
            }
            .defaultScrollAnchor(.bottom)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .scrollDismissesKeyboard(.interactively)
            .background(KestaColor.ground)
            .animation(.chat(reduceMotion: reduceMotion), value: model.messages)
            .animation(.chat(reduceMotion: reduceMotion), value: model.isWorking)
            .animation(.chat(reduceMotion: reduceMotion), value: model.isAnalyzing)
            .safeAreaBar(edge: .top) {
                ChatHeader {
                    EmptyView()
                } trailing: {
                    Menu {
                        Button("Clear conversation", systemImage: "trash", role: .destructive) {
                            confirmingClear = true
                        }
                        .disabled(model.messages.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(KestaColor.ink)
                            .frame(width: HitTarget.standard, height: HitTarget.standard)
                            .contentShape(.circle)
                    }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(Text("More"))
                }
            }
            .safeAreaBar(edge: .bottom) {
                CoachComposer(model: model, focused: $composing)
            }
            .onChange(of: model.messages.count) { scrollToEnd() }
            .onAppear { model.appeared() }
            .onChange(of: model.isWorking) { scrollToEnd() }
            .onChange(of: model.isAnalyzing) { scrollToEnd() }
            .onChange(of: composing) { _, isComposing in
                // Load the on-device model while the athlete types, so the answer comes sooner.
                if isComposing { model.prewarm() }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .confirmationDialog("Clear the conversation?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear conversation", role: .destructive) {
                    withAnimation(reduceMotion ? nil : .kestaFade) { model.clear() }
                }
            } message: {
                Text("Your plan, sessions and progress stay as they are.")
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.sentCount)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.replyCount)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.appliedCount)
            .tint(KestaColor.ink)
        }
    }

    /// Scrolls to the newest message once it has been laid out, so it lands above the composer.
    private func scrollToEnd() {
        Task {
            // Once after layout, and again once insertions and the answer area have settled.
            try? await Task.sleep(for: .milliseconds(50))
            scrollRequest += 1
            try? await Task.sleep(for: .milliseconds(380))
            scrollRequest += 1
        }
    }

    private static let end = "end"
}

extension CoachMessage {
    var side: ChatSide { speaker == .coach ? .coach : .athlete }
}

// MARK: - Suggestions

/// Up to three things to ask, from the plan as it is, on the athlete's side as outlines of
/// their bubbles, ready to send.
private struct CoachSuggestions: View {
    let suggestions: [String]
    let send: (String) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: Spacing.small) {
            ForEach(suggestions, id: \.self) { suggestion in
                ChatRow(.athlete) {
                    Button {
                        send(suggestion)
                    } label: {
                        Text(suggestion)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KestaColor.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Spacing.medium + Spacing.xSmall)
                            .padding(.vertical, Spacing.small + Spacing.xxSmall)
                            .frame(minHeight: HitTarget.standard)
                            .overlay(RoundedRectangle(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous).strokeBorder(KestaColor.hairline, lineWidth: 1))
                            .contentShape(.rect(cornerRadius: ChatMetrics.bubbleRadius))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.trailing, ChatMetrics.tail)
                    .accessibilityHint(Text("Sends this to the coach"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - The thread

private struct MessageRow: View {
    let message: CoachMessage
    let hasTail: Bool
    let model: CoachModel

    var body: some View {
        switch message.speaker {
        case .athlete:
            VStack(alignment: .trailing, spacing: 0) {
                ChatRow(.athlete) {
                    ChatBubble(message.text, side: .athlete, hasTail: hasTail)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("You: \(message.text)"))
                }
                if model.retryableID == message.id {
                    // Stopped, or Kesta quit before the coach answered.
                    HStack(spacing: Spacing.medium) {
                        Text("Not answered")
                            .font(.caption)
                            .foregroundStyle(KestaColor.inkMuted)
                        retryButton
                    }
                    .padding(.trailing, ChatMetrics.tail + Spacing.medium)
                }
            }
        case .coach:
            VStack(alignment: .leading, spacing: Spacing.small) {
                ChatRow(.coach) {
                    ChatBubble(attributed: Self.styled(message.text), side: .coach, hasTail: hasTail)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Coach Kai: \(message.text)"))
                }
                if let id = message.receiptFor, let done = model.store.snapshot?.sessions.first(where: { $0.id == id }) {
                    ReceiptShape(record: done.record)
                        .padding(.leading, ChatMetrics.tail)
                }
                if message.showsPlan == true, let block = model.store.snapshot?.block {
                    PlanCard(block: block)
                        .padding(.leading, ChatMetrics.tail)
                        .padding(.trailing, Spacing.xLarge)
                }
                if let proposal = message.proposal {
                    ChangeCard(proposal: proposal, canUndo: model.canUndo(message.id)) {
                        model.apply(message.id)
                    } onNotNow: {
                        model.notNow(message.id)
                    } onUndo: {
                        model.undo(message.id)
                    }
                    .padding(.leading, ChatMetrics.tail)
                    .padding(.trailing, Spacing.xLarge)
                }
                if message.source != nil || model.retryableID == message.id {
                    HStack(spacing: Spacing.large) {
                        if let source = message.source {
                            SourceBadge(source: source)
                        }
                        if model.retryableID == message.id {
                            retryButton
                        }
                    }
                    .padding(.leading, ChatMetrics.tail + Spacing.medium)
                    .frame(minHeight: Spacing.large)
                }
            }
        }
    }

    private var retryButton: some View {
        Button("Try again", systemImage: "arrow.clockwise", action: model.retry)
            .labelStyle(.titleAndIcon)
            .font(.numeral(.caption, weight: .medium))
            .foregroundStyle(KestaColor.ink)
            .frame(minHeight: HitTarget.standard)
            .contentShape(.rect)
            .accessibilityHint(Text("Asks the coach again"))
    }

    /// Inline emphasis a model may write (**bold**, *italic*); anything else stays plain. Links
    /// lose their address, so nothing the coach writes can be tapped.
    static func styled(_ text: String) -> AttributedString {
        guard var styled = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        styled.link = nil
        return styled
    }
}

/// A finished session's shape as it was done, small under Kai's receipt.
private struct ReceiptShape: View {
    let record: SessionRecord

    var body: some View {
        StructureStrip(steps: record.steps.map { SessionStep($0.role, .time(seconds: max($0.actualSeconds, 1)), $0.effort) }, current: nil, currentProgress: 0)
            .frame(width: 168, height: 28)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small + Spacing.xxSmall)
            .background(KestaColor.surface, in: .rect(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Kai's typing dots while the coach works, with what it's doing under them in small type.
struct ThinkingLine: View {
    let activity: CoachActivity?
    /// A fixed line in place of the coach's live activity.
    var label: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            ChatRow(.coach) { TypingIndicator() }
            ShimmerText(label ?? activity?.line ?? "Thinking…")
                .font(.footnote)
                .contentTransition(.opacity)
                .animation(.kestaFade, value: activity)
                .padding(.leading, ChatMetrics.tail + Spacing.medium)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Muted text with a highlight that sweeps across it. Still with Reduce Motion.
private struct ShimmerText: View {
    let text: LocalizedStringResource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: LocalizedStringResource) {
        self.text = text
    }

    var body: some View {
        let label = Text(text).foregroundStyle(KestaColor.inkMuted)
        if reduceMotion {
            label
        } else {
            label.overlay {
                TimelineView(.animation) { context in
                    let period = 1.8
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    let centre = phase * 1.8 - 0.4
                    LinearGradient(
                        colors: [KestaColor.ink.opacity(0), KestaColor.ink, KestaColor.ink.opacity(0)],
                        startPoint: UnitPoint(x: centre - 0.25, y: 0.5),
                        endPoint: UnitPoint(x: centre + 0.25, y: 0.5)
                    )
                }
                .mask(label)
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Composer

/// The message field, the mic and the send button in a glass capsule pinned over the tab bar.
private struct CoachComposer: View {
    @Bindable var model: CoachModel
    var focused: FocusState<Bool>.Binding
    @State private var speech = SpeechInput()
    /// What was in the field when listening started; the transcript follows it.
    @State private var typedBeforeListening = ""
    @State private var micProblem: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let micProblem {
                Text(micProblem)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.large)
                    .transition(.opacity)
            }
            if model.draft.count >= CoachModel.maximumDraftLength {
                Text("That's the most Kai can read at once.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.large)
                    .transition(.opacity)
            }
            ChatComposer(canSend: model.canSend, onSend: send) {
                TextField(isListening ? "Listening…" : "Message Coach Kai", text: $model.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .focused(focused)
                    .padding(.vertical, Spacing.medium)
            } accessory: {
                if model.isWorking {
                    stopButton
                } else {
                    micButton
                }
            }
            Text("Kai is AI and can make mistakes.")
                .font(.caption2)
                .foregroundStyle(KestaColor.inkFaint)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        // The same side inset as the tab bar below it.
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
        .animation(.kestaFade, value: micProblem == nil)
        .animation(.kestaFade, value: model.isWorking)
        .animation(.kestaFade, value: model.draft.count >= CoachModel.maximumDraftLength)
        .onChange(of: model.draft) { _, draft in
            if draft.count > CoachModel.maximumDraftLength { model.draft = String(draft.prefix(CoachModel.maximumDraftLength)) }
        }
        .onChange(of: speech.transcript) { _, heard in
            guard isListening else { return }
            model.draft = [typedBeforeListening, heard].filter { !$0.isEmpty }.joined(separator: " ")
        }
        .onDisappear { speech.cancel() }
        .task(id: speech.state) {
            // Sends by itself once the athlete stops talking, as the mid-session panel does.
            guard speech.state == .listening else { return }
            while !Task.isCancelled, speech.state == .listening {
                try? await Task.sleep(for: .milliseconds(200))
                if let silence = speech.silence, silence >= LiveSessionModel.endOfTurn {
                    finishDictation()
                    return
                }
            }
        }
        .task(id: ComposeRequest.shared.count) {
            // Another tab asked to talk to Kai: focus the field once the tab switch settles.
            guard ComposeRequest.shared.pending else { return }
            ComposeRequest.shared.pending = false
            // The tab bar can take focus back while the tab switches, so ask until it holds.
            for _ in 0..<5 where !focused.wrappedValue {
                try? await Task.sleep(for: .milliseconds(300))
                focused.wrappedValue = true
            }
        }
    }

    private var isListening: Bool { speech.state != .idle }

    private var micButton: some View {
        Button(action: toggleListening) {
            Image(systemName: isListening ? "stop.fill" : "mic")
                .font(.body.weight(.medium))
                .foregroundStyle(isListening ? KestaColor.ground : KestaColor.ink)
                .frame(width: ComposerButton.size, height: ComposerButton.size)
                .background(isListening ? KestaColor.ink : .clear, in: .circle)
                .symbolEffect(.pulse, options: .repeating, isActive: speech.state == .preparing)
                .frame(width: ChatMetrics.composerHeight, height: ChatMetrics.composerHeight)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(isListening ? Text("Stop listening") : Text("Talk to the coach"))
        .accessibilityHint(isListening ? Text("Sends what you said to the coach") : Text("Turns what you say into text, on this iPhone"))
    }

    /// Takes the mic's place while the coach works.
    private var stopButton: some View {
        Button(action: model.stop) {
            Image(systemName: "stop.fill")
                .font(.body.weight(.medium))
                .foregroundStyle(KestaColor.ground)
                .frame(width: ComposerButton.size, height: ComposerButton.size)
                .background(KestaColor.ink, in: .circle)
                .frame(width: ChatMetrics.composerHeight, height: ChatMetrics.composerHeight)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .transition(.opacity)
        .accessibilityLabel(Text("Stop"))
        .accessibilityHint(Text("Stops the coach's answer. Your plan stays as it is."))
    }

    /// Stops listening and sends what was heard, with anything typed before it.
    private func finishDictation() {
        Task {
            let heard = await speech.stop()
            guard !heard.isEmpty else { return }
            model.draft = [typedBeforeListening, heard].filter { !$0.isEmpty }.joined(separator: " ")
            model.send()
        }
    }

    private func toggleListening() {
        micProblem = nil
        if isListening {
            finishDictation()
        } else {
            typedBeforeListening = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                do throws(SpeechInput.Problem) {
                    try await speech.start()
                } catch {
                    micProblem = error.message
                }
            }
        }
    }

    private func send() {
        if isListening { speech.cancel() }
        model.send()
    }

    private enum ComposerButton {
        static let size: CGFloat = 36
    }
}

private extension SpeechInput.Problem {
    var message: LocalizedStringResource {
        switch self {
        case .microphoneDenied: "Kesta can't use the microphone. You can turn it on in Settings, or type instead."
        case .unsupported: "Speech to text isn't available on this iPhone. You can type instead."
        case .modelUnavailable: "The speech model couldn't be downloaded. Try again when you're online, or type instead."
        case .audioUnavailable: "The microphone is busy. Try again in a moment, or type instead."
        }
    }
}

// MARK: - Opening the tab from elsewhere

/// Switches to the Coach tab. Set by `MainView`.
struct TalkToCoachAction {
    var action: () -> Void = {}

    func callAsFunction() { action() }

    /// Switches to the Coach tab with the message field focused, ready to type or talk.
    @MainActor func compose() {
        ComposeRequest.shared.pending = true
        ComposeRequest.shared.count += 1
        action()
    }
}

/// A request from another tab to open the Coach tab with the message field focused. One per
/// app, like the tab selection it travels with.
@MainActor
@Observable
final class ComposeRequest {
    static let shared = ComposeRequest()
    var pending = false
    var count = 0
}

extension EnvironmentValues {
    @Entry var talkToCoach = TalkToCoachAction()
}

// MARK: - Previews

#if DEBUG
extension TrainingStore {
    /// A plan four days in, kept in a temporary file.
    static func coachPreview() -> TrainingStore {
        let store = TrainingStore(fileURL: URL.temporaryDirectory.appending(path: "coach-preview-\(UUID().uuidString).json"))
        let profile = AthleteProfile(
            goal: .getFitter, modes: [.outdoorRun, .indoorBike],
            current: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate),
            birthYear: 1990, sex: .female, weightKg: 62, heightCm: 168,
            availability: Availability(weekdays: [2, 4, 6, 7], maxSessionMinutes: 60, sessionsPerWeek: 3, longDay: 7),
            health: HealthScreen()
        )
        let start = Calendar.current.date(byAdding: .day, value: -4, to: .now) ?? .now
        let result = RuleBasedPlanner().makeBlock(for: profile, fitness: .nonExercise(for: profile, on: start), startingOn: start)
        store.save(profile: profile, result: result, authorship: nil)
        return store
    }
}

extension CoachModel {
    /// A thread with a change the coach proposed, in `state`.
    static func preview(state: CoachProposal.State? = nil, latency: Duration = .seconds(1)) -> CoachModel {
        let store = TrainingStore.coachPreview()
        let model = CoachModel(coach: FakeCoach(latency: latency), store: store, thread: CoachThread(fileURL: nil))
        guard let state else { return model }
        let calendar = Calendar.current
        let nextWeek = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: .now)) ?? .now
        let through = calendar.date(byAdding: .day, value: 6, to: nextWeek) ?? nextWeek
        let edit = PlanEdit.away(from: nextWeek, through: through, trainOn: [])
        var messages = [
            CoachMessage(speaker: .athlete, text: "I'm on vacation next week and can only train on Wednesday", date: .now.addingTimeInterval(-90)),
        ]
        var reply = CoachMessage(speaker: .coach, text: "I've put your most important session on the day you're free. The sessions you can't do are skipped, not crammed in later. Check it below and apply it if it looks right.", date: .now.addingTimeInterval(-80), source: .onDevice)
        if case .success(let result) = store.preview(edit) {
            reply.proposal = CoachProposal(edit: edit, title: edit.title, changes: result.revision.changes.map(ChangeLine.init), state: state)
        }
        messages.append(reply)
        messages.append(CoachMessage(speaker: .athlete, text: "Why is my next session easy?", date: .now.addingTimeInterval(-40)))
        messages.append(CoachMessage(speaker: .coach, text: "Easy days build the aerobic base that makes the hard days count, and they leave your legs fresh for Saturday's intervals.", date: .now.addingTimeInterval(-30), source: .cloud(model: "gemini-4-hydrogen")))
        model.seed(messages)
        return model
    }
}

#Preview("Empty") {
    CoachView(model: .preview())
}

#Preview("Change, pending") {
    CoachView(model: .preview(state: .pending))
}

#Preview("Change, applied") {
    CoachView(model: .preview(state: .applied))
}

#Preview("Thinking") {
    let model = CoachModel.preview(latency: .seconds(600))
    CoachView(model: model)
        .task { model.send("How is my fitness trending?") }
}

#Preview("Large text") {
    CoachView(model: .preview(state: .pending))
        .dynamicTypeSize(.accessibility5)
}
#endif
