import CoachKit
import SwiftUI
import TrainingKit

/// The Coach tab: one long conversation. Coach messages read full width like an assistant's,
/// the athlete's sit in a quiet bubble on the right, and a plan change arrives as a card to
/// apply with one tap.
struct CoachView: View {
    @Bindable var model: CoachModel
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var confirmingClear = false
    @FocusState private var composing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.messages.isEmpty && !model.isWorking {
                        CoachWelcome { suggestion in
                            model.send(String(localized: suggestion))
                        }
                        .transition(.opacity)
                    }
                    ForEach(model.days) { day in
                        DayHeader(date: day.messages.first?.date ?? day.day)
                        ForEach(day.messages) { message in
                            MessageRow(message: message, model: model)
                                .padding(.bottom, Spacing.xLarge)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: Spacing.medium)))
                        }
                    }
                    if model.isWorking {
                        ThinkingLine(activity: model.activity)
                            .padding(.bottom, Spacing.xLarge)
                            .transition(.opacity)
                            .id("thinking")
                    }
                }
                .screenPadding()
                .padding(.top, Spacing.small)
            }
            .scrollPosition($position)
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .background(KestaColor.ground)
            .animation(reduceMotion ? .kestaFade : .kesta, value: model.messages)
            .animation(.kestaFade, value: model.isWorking)
            .safeAreaBar(edge: .bottom) {
                CoachComposer(model: model, focused: $composing)
            }
            .onChange(of: model.messages.count) { scrollToEnd() }
            .onChange(of: model.isWorking) { scrollToEnd() }
            .onChange(of: composing) { _, isComposing in
                // Load the on-device model while the athlete types, so the answer comes sooner.
                if isComposing { model.prewarm() }
            }
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Clear conversation", systemImage: "trash", role: .destructive) {
                            confirmingClear = true
                        }
                        .disabled(model.messages.isEmpty)
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                }
            }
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
            try? await Task.sleep(for: .milliseconds(50))
            withAnimation(reduceMotion ? nil : .kesta) { position.scrollTo(edge: .bottom) }
        }
    }
}

// MARK: - Welcome

/// The empty thread: a greeting, what the coach can do, and four things to ask.
private struct CoachWelcome: View {
    let send: (LocalizedStringResource) -> Void

    private let suggestions: [LocalizedStringResource] = [
        "I'm on vacation next week and can only train on Wednesday",
        "Why is my next session easy?",
        "How is my fitness trending?",
        "Move my next session to tomorrow",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Good to see you. What's on your mind?")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("I can see your plan, your sessions and your fitness. Ask me about any of it, or tell me what's changed and I'll fit your plan around it.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: Spacing.small) {
                GroupLabel("try asking")
                ForEach(suggestions, id: \.key) { suggestion in
                    Button {
                        send(suggestion)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                            Text(suggestion)
                                .font(.subheadline)
                                .foregroundStyle(KestaColor.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(KestaColor.inkFaint)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, Spacing.large)
                        .padding(.vertical, Spacing.medium)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
                        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
                        .contentShape(.rect(cornerRadius: Radius.card))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(Text("Sends this to the coach"))
                }
            }
        }
        .padding(.bottom, Spacing.xLarge)
    }
}

// MARK: - The thread

/// The day over a run of messages, quiet and centred: "today · 09:41".
private struct DayHeader: View {
    let date: Date

    var body: some View {
        Text(label)
            .font(.unit)
            .foregroundStyle(KestaColor.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.large)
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

private struct MessageRow: View {
    let message: CoachMessage
    let model: CoachModel

    var body: some View {
        switch message.speaker {
        case .athlete:
            AthleteBubble(text: message.text)
        case .coach:
            VStack(alignment: .leading, spacing: Spacing.medium) {
                CoachText(text: message.text, source: message.source)
                if let proposal = message.proposal {
                    ChangeCard(proposal: proposal, canUndo: model.canUndo(message.id)) {
                        model.apply(message.id)
                    } onNotNow: {
                        model.notNow(message.id)
                    } onUndo: {
                        model.undo(message.id)
                    }
                }
                HStack(spacing: Spacing.large) {
                    if let source = message.source {
                        SourceBadge(source: source)
                    }
                    if model.retryableID == message.id {
                        Button("Try again", systemImage: "arrow.clockwise", action: model.retry)
                            .labelStyle(.titleAndIcon)
                            .font(.numeral(.caption, weight: .medium))
                            .foregroundStyle(KestaColor.ink)
                            .frame(minHeight: HitTarget.standard)
                            .contentShape(.rect)
                            .accessibilityHint(Text("Asks the coach again"))
                    }
                }
                .frame(minHeight: Spacing.xLarge)
            }
        }
    }
}

/// The athlete's words, in a quiet surface bubble on the right.
private struct AthleteBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(KestaColor.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .background(KestaColor.raised, in: .rect(cornerRadius: Radius.card))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, Spacing.huge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("You: \(text)"))
    }
}

/// The coach's words, full width with no bubble.
private struct CoachText: View {
    let text: String
    let source: CoachSource?

    var body: some View {
        Text(Self.styled(text))
            .font(.body)
            .foregroundStyle(KestaColor.ink)
            .lineSpacing(Spacing.xxSmall)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text("Coach: \(text)"))
    }

    /// Inline emphasis a model may write (**bold**, *italic*); anything else stays plain.
    static func styled(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// What the coach is doing while it works, with a gentle shimmer.
struct ThinkingLine: View {
    let activity: CoachActivity?

    var body: some View {
        HStack(spacing: Spacing.small) {
            LiveDot()
            ShimmerText(activity?.line ?? "Thinking…")
                .font(.subheadline)
                .contentTransition(.opacity)
                .animation(.kestaFade, value: activity)
        }
            .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A small signal dot that breathes while the coach works: the one live thing on screen.
/// Still with Reduce Motion.
private struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(KestaColor.signal)
            .frame(width: Spacing.small, height: Spacing.small)
            .opacity(dim ? 0.35 : 1)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
            }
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

    private static let height = HitTarget.standard + Spacing.small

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
            HStack(alignment: .bottom, spacing: 0) {
                TextField(isListening ? "Listening…" : "Message your coach", text: $model.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .focused(focused)
                    .padding(.vertical, Spacing.medium)
                    .padding(.leading, Spacing.large)
                    .frame(minHeight: Self.height)

                micButton
                sendButton
            }
            .padding(.trailing, Spacing.xxSmall)
            .glassEffect(.regular, in: .rect(cornerRadius: Self.height / 2))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        // The same side inset as the tab bar below it.
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
        .animation(.kestaFade, value: micProblem == nil)
        .onChange(of: speech.transcript) { _, heard in
            guard isListening else { return }
            model.draft = [typedBeforeListening, heard].filter { !$0.isEmpty }.joined(separator: " ")
        }
        .onDisappear { speech.cancel() }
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
                .frame(width: Self.height, height: Self.height)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .disabled(model.isWorking)
        .accessibilityLabel(isListening ? Text("Stop listening") : Text("Talk to the coach"))
        .accessibilityHint(isListening ? Text("Puts what you said in the message") : Text("Turns what you say into text, on this iPhone"))
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.body.weight(.semibold))
                .foregroundStyle(KestaColor.ground)
                .frame(width: ComposerButton.size, height: ComposerButton.size)
                .background(model.canSend ? KestaColor.signal : KestaColor.inkFaint, in: .circle)
                .frame(width: Self.height, height: Self.height)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .disabled(!model.canSend)
        .animation(.kestaFade, value: model.canSend)
        .accessibilityLabel(Text("Send"))
    }

    private func toggleListening() {
        micProblem = nil
        if isListening {
            Task {
                let heard = await speech.stop()
                if !heard.isEmpty {
                    model.draft = [typedBeforeListening, heard].filter { !$0.isEmpty }.joined(separator: " ")
                }
            }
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
