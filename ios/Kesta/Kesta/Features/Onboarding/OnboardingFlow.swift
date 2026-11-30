import CoachKit
import SwiftUI
import TrainingKit

/// First run: one conversation with Coach Kai. Kai introduces the approach, asks each question
/// in turn while the composer offers the right way to answer, builds the plan and sends it.
/// Starting training saves the plan, which hands over to the main app; there's no way back into
/// onboarding after.
struct OnboardingFlow: View {
    let store: TrainingStore
    let coach: any Coach
    @Environment(AppEnvironment.self) private var environment
    @State private var chat: OnboardingChat?

    var body: some View {
        ZStack {
            KestaColor.ground.ignoresSafeArea()
            if let chat {
                OnboardingThread(chat: chat) { editing in
                    environment.continuesInCoach = editing
                    chat.startTraining(in: store)
                }
            }
        }
        .onAppear {
            guard chat == nil else { return }
            chat = OnboardingChat(health: environment.health, preferences: environment.preferences, coach: coach)
        }
    }
}

/// The thread: Kai's header, the messages, and the answer area at the bottom.
struct OnboardingThread: View {
    let chat: OnboardingChat
    let onStart: (_ editing: Bool) -> Void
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
            }
            .animation(.kestaFade, value: chat.canGoBack)
        }
        .safeAreaBar(edge: .bottom) {
            OnboardingAnswerPanel(chat: chat, maxHeight: max(height * 0.48, 220), onStart: onStart)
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
        case .cloudDisclosure:
            ChatRow(.coach) { CloudDisclosureCard() }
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
    @State private var chat = OnboardingChat(health: HealthService(), preferences: Preferences(), coach: FakeCoach(latency: .seconds(1)), pace: 0.6)

    var body: some View {
        OnboardingThread(chat: chat) { _ in }
    }
}

#Preview("Onboarding") {
    OnboardingPreview()
}

#Preview("Onboarding, AX3") {
    OnboardingPreview()
        .dynamicTypeSize(.accessibility3)
}
#endif
