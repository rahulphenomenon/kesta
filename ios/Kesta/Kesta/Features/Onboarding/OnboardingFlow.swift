import CoachKit
import ProductKit
import SwiftUI
import TrainingKit

/// First run: one conversation with Coach Kai. Kai introduces the approach, asks each question
/// in turn while the composer offers the right way to answer, builds the plan and sends it.
/// Starting training saves the plan, which hands over to the main app.
///
/// With a `setup`, the same conversation runs over a plan that's already there, with the last
/// answers filled in. That plan stays exactly as it is until the new one is started, so leaving
/// halfway loses nothing.
struct OnboardingFlow: View {
    let store: TrainingStore
    let coach: any Coach
    var setup: OnboardingSetup?
    /// Offered under the first button to someone who already uses Kesta. Hidden when `nil`.
    var onRestore: (() -> Void)?
    /// Called with each question as Kai asks it.
    var onMilestone: ((OnboardingQuestion) -> Void)?
    /// Closes the conversation when it was opened over a plan: whether a new one was started.
    var onClose: ((_ saved: Bool) -> Void)?
    @Environment(AppEnvironment.self) private var environment
    @State private var chat: OnboardingChat?

    var body: some View {
        ZStack {
            KestaColor.ground.ignoresSafeArea()
            if let chat {
                OnboardingThread(chat: chat, onStart: { editing in
                    if setup == nil {
                        EarlierVersion().greeted()
                        environment.continuesInCoach = editing
                        environment.introducesPro = !editing
                        environment.analytics.track(.onboardingCompleted(
                            seconds: Int(Date.now.timeIntervalSince(chat.startedAt)),
                            planSource: chat.model.authorship?.source.measured ?? .rules
                        ))
                    } else {
                        environment.analytics.track(.newPlanStarted)
                    }
                    chat.startTraining(in: store)
                    onClose?(true)
                }, onRestore: onRestore, onKeep: setup == nil ? nil : { onClose?(false) })
            }
        }
        .onAppear {
            guard chat == nil else { return }
            let model = OnboardingModel()
            if let setup { model.prefill(from: setup) }
            // A changed setup keeps no draft: the plan it changes is still there.
            let chat = OnboardingChat(model: model, health: environment.health, preferences: environment.preferences, coach: coach, drafts: setup == nil ? OnboardingDraftStore() : nil)
            chat.followsEarlierVersion = EarlierVersion().greets
            chat.onMilestone = onMilestone
            chat.onCloudAnswer = { [weak environment] in environment?.answerCloudCoaching($0, from: .onboarding) }
            self.chat = chat
        }
    }
}

extension AppEnvironment {
    /// Counts how far onboarding got, each step once, so a step that loses people shows up. Never
    /// what was answered.
    func reached(_ question: OnboardingQuestion) {
        guard question != .start else { return analytics.track(.onboardingStarted) }
        guard let step = question.step, countedSteps.insert(step).inserted else { return }
        analytics.track(.onboardingStepReached(step))
    }
}

private extension OnboardingQuestion {
    /// The step a question belongs to. `nil` for the start, and where someone too young stops:
    /// nothing about them is counted.
    var step: AnalyticsEvent.OnboardingStep? {
        switch self {
        case .start, .tooYoung: nil
        case .birthYear, .birthday: .age
        case .goal, .eventDate, .eventGoal: .goal
        case .machines: .equipment
        case .appleHealth: .healthAccess
        case .fitness, .cooperDistance, .mileTime, .labValue: .fitness
        case .height, .weight, .sex: .body
        case .knowsHeartRates, .heartRates: .heartRates
        case .schedule, .longestSession, .longDay: .schedule
        case .safety: .safety
        case .cloudCoaching: .cloudCoaching
        case .finish: .plan
        }
    }
}

/// The thread: Kai's header, the messages, and the answer area at the bottom.
struct OnboardingThread: View {
    let chat: OnboardingChat
    let onStart: (_ editing: Bool) -> Void
    var onRestore: (() -> Void)?
    var onKeep: (() -> Void)?
    /// Bumped to scroll to the newest message.
    @State private var scrollRequest = 0
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let positions = ChatGroupPosition.positions(for: chat.messages.map(\.side))
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 0) {
                ChatTimestamp(date: chat.startedAt)
                ForEach(Array(chat.messages.enumerated()), id: \.element.id) { index, message in
                    OnboardingMessageView(message: message, hasTail: positions[index].isLast, chat: chat)
                        .padding(.top, index == 0 ? 0 : positions[index].topGap)
                        .transition(.chatMessage(message.side, reduceMotion: reduceMotion))
                }
                if chat.isTyping {
                    ChatRow(.coach) { TypingIndicator() }
                        .padding(.top, chat.messages.last?.side == .coach ? ChatMetrics.groupGap : ChatMetrics.turnGap)
                        .transition(.chatMessage(.coach, reduceMotion: reduceMotion))
                }
                Color.clear
                    .frame(height: Spacing.large)
                    .id(Self.end)
            }
            .padding(.horizontal, ChatMetrics.threadMargin)
            // A tap anywhere in the thread shows the rest of what Kai is saying at once.
            .contentShape(.rect)
            .onTapGesture(perform: chat.hurry)
        }
        .onChange(of: scrollRequest) {
            withAnimation(reduceMotion ? .chatFade : .kesta) { proxy.scrollTo(Self.end, anchor: .bottom) }
        }
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .animation(.chat(reduceMotion: reduceMotion), value: chat.messages)
        .animation(.chat(reduceMotion: reduceMotion), value: chat.isTyping)
        .safeAreaBar(edge: .top) {
            ChatHeader {
                if chat.canGoBack {
                    ChatHeaderButton(action: chat.goBack) {
                        Image(systemName: "chevron.backward")
                    }
                    .accessibilityLabel(Text("Change the last answer"))
                    .transition(.opacity)
                }
            } trailing: {
                if let onKeep {
                    ChatHeaderButton(action: onKeep) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("Keep my current plan"))
                }
            }
            .animation(.kestaFade, value: chat.canGoBack)
        }
        .safeAreaBar(edge: .bottom) {
            OnboardingAnswerPanel(chat: chat, maxHeight: max(height * 0.48, 220), onStart: onStart, onRestore: onRestore, onKeep: onKeep)
                // When the answers change height, the newest message stays just above them.
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in scrollToEnd() }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .background(KestaColor.ground)
        // The whole screen's height, measured outside the bars: the answer area's limit must
        // not depend on the answer area, or a tall one would chase its own size.
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { height = $0 }
        .onChange(of: chat.messages.count) { scrollToEnd() }
        .onChange(of: chat.isTyping) { scrollToEnd() }
        .onChange(of: chat.prompt) { scrollToEnd() }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.answerCount)
        .sensoryFeedback(.success, trigger: chat.prompt == .finish)
        .task { chat.start() }
    }

    /// Keeps the newest message in view, once it has been laid out above the answer area.
    private func scrollToEnd() {
        Task {
            // Once after layout, and again once insertions and the answer area have settled.
            try? await Task.sleep(for: .milliseconds(60))
            scrollRequest += 1
            try? await Task.sleep(for: .milliseconds(380))
            scrollRequest += 1
            // And once more after the answer tray's entrance has finished and its height has
            // settled, so it never covers Kai's question.
            try? await Task.sleep(for: .milliseconds(420))
            scrollRequest += 1
        }
    }

    private static let end = "end"

}

/// One message in the thread. The athlete's answers can be tapped to change them.
private struct OnboardingMessageView: View {
    let message: OnboardingMessage
    let hasTail: Bool
    let chat: OnboardingChat

    var body: some View {
        switch message.content {
        case .text(let text, let source):
            ChatRow(message.side) {
                if message.side == .athlete, let question = message.answers, chat.canChange(question) {
                    Button { chat.reopen(question) } label: { bubble(text) }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(Text("You: \(text)"))
                        .accessibilityHint(Text("Changes this answer"))
                } else {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        bubble(text)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(message.side == .coach ? Text("Coach Kai: \(text)") : Text("You: \(text)"))
                        if let source {
                            SourceBadge(source: source)
                                .padding(.leading, ChatMetrics.tail + Spacing.medium)
                        }
                    }
                }
            }
        case .healthFitness(let text):
            VStack(alignment: .leading, spacing: 0) {
                ChatRow(.coach) {
                    bubble(text)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Coach Kai: \(text)"))
                }
                if chat.canChangeHealthFitness {
                    Button("Use a different number", action: chat.useDifferentFitness)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                        .frame(minHeight: HitTarget.standard)
                        .contentShape(.rect)
                        .padding(.leading, ChatMetrics.tail + Spacing.medium)
                        .accessibilityHint(Text("Asks for your fitness another way"))
                }
            }
        case .approach:
            ChatRow(.coach) { ApproachCard() }
        case .healthInfo:
            ChatRow(.coach) { HealthInfoCard() }
        case .cloudInfo:
            ChatRow(.coach) { CloudCoachingCard() }
        case .plan:
            if let block = chat.model.result?.block {
                ChatRow(.coach) { PlanCard(block: block) }
            }
        }
    }

    private func bubble(_ text: String) -> some View {
        ChatBubble(text, side: message.side, hasTail: hasTail)
    }
}

// MARK: - Previews

#if DEBUG
/// The conversation with a fake coach and fast pacing, without the app's services.
private struct OnboardingPreview: View {
    @State private var chat: OnboardingChat

    init(setup: OnboardingSetup? = nil) {
        let model = OnboardingModel()
        if let setup { model.prefill(from: setup) }
        _chat = State(initialValue: OnboardingChat(model: model, health: HealthService(), preferences: Preferences(), coach: FakeCoach(latency: .seconds(1)), pace: 0.6))
    }

    var body: some View {
        OnboardingThread(chat: chat, onStart: { _ in }, onRestore: {}, onKeep: chat.isChangingSetup ? {} : nil)
    }
}

#Preview("Changing the setup") {
    OnboardingPreview(setup: OnboardingSetup(
        profile: AthleteProfile(
            goal: .getFitter, modes: [.outdoorRun, .rower], current: .matching(.intermediate), birthYear: 1990, sex: .female,
            weightKg: 62, heightCm: 168, availability: Availability(weekdays: [2, 4, 6, 7], maxSessionMinutes: 60, sessionsPerWeek: 4), health: HealthScreen()
        ),
        fitness: FitnessEstimate(vo2Max: 42, source: .benchmark(.cooper12Minute), measuredAt: .now),
        start: .now
    ))
}

#Preview("Onboarding") {
    OnboardingPreview()
}

#Preview("Onboarding, AX3") {
    OnboardingPreview()
        .dynamicTypeSize(.accessibility3)
}
#endif
