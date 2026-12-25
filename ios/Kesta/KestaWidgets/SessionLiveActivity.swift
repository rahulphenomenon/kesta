import ActivityKit
import SwiftUI
import WidgetKit

@main
struct KestaWidgets: WidgetBundle {
    var body: some Widget {
        SessionLiveActivity()
    }
}

/// The session at a glance: the step, its effort and the time left, readable mid-rep.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.ground)
                .activitySystemActionForegroundColor(Color.ink)
        } dynamicIsland: { context in
            let state = context.state
            // Kesta stopped updating: what's shown was true, but the step may be over.
            let isStale = context.isStale && !state.isPaused && !state.isFinished
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.isFinished ? "Session done" : state.step)
                            .font(.system(.subheadline, design: .monospaced, weight: .medium))
                            // The strip below carries the signal colour for the live step.
                            .foregroundStyle(state.isWork && !state.isPaused ? Color.ink : Color.inkMuted)
                            .lineLimit(1)
                        Text(state.isFinished ? context.attributes.title : state.effort)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StepClock(state: state, isStale: isStale)
                        .font(.system(size: 36, weight: .light, design: .monospaced))
                        .foregroundStyle(state.isPaused ? Color.inkMuted : Color.ink)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 120, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        StepStrip(bars: state.bars, current: state.current, isFinished: state.isFinished, isPaused: state.isPaused)
                            .frame(height: 16)
                        NextLine(state: state, isStale: isStale)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Text(state.isFinished ? "Done" : state.step)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .foregroundStyle(state.isWork && !state.isPaused ? Color.signal : Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.leading, 2)
            } compactTrailing: {
                StepClock(state: state, isStale: isStale)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(state.isPaused ? Color.inkMuted : Color.ink)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 52, alignment: .trailing)
            } minimal: {
                if let end = state.stepEnd, !state.isPaused, !state.isFinished, !isStale {
                    ProgressView(timerInterval: state.stepStart...end, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                    .tint(state.isWork ? Color.signal : Color.ink)
                } else {
                    Image(systemName: isStale ? "arrow.up.forward.app" : state.isPaused ? "pause.fill" : "checkmark")
                        .foregroundStyle(Color.ink)
                }
            }
            .keylineTint(state.isWork && !state.isPaused ? Color.signal : Color.inkMuted)
        }
    }
}

private struct LockScreenView: View {
    let attributes: SessionActivityAttributes
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let isStale = self.isStale && !state.isPaused && !state.isFinished
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.isFinished ? "Session done" : state.step)
                        .font(.system(.subheadline, design: .monospaced, weight: .medium))
                        // The strip below carries the signal colour for the live step.
                        .foregroundStyle(state.isWork && !state.isPaused ? Color.ink : Color.inkMuted)
                        .lineLimit(1)
                    Text(state.isFinished ? attributes.title : state.effort)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                if !state.isFinished {
                    StepClock(state: state, isStale: isStale)
                        .font(.system(size: 48, weight: .light, design: .monospaced))
                        .foregroundStyle(state.isPaused ? Color.inkMuted : Color.ink)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 150, alignment: .trailing)
                }
            }
            StepStrip(bars: state.bars, current: state.current, isFinished: state.isFinished, isPaused: state.isPaused)
                .frame(height: 22)
            HStack(alignment: .firstTextBaseline) {
                NextLine(state: state, isStale: isStale)
                Spacer(minLength: 8)
                Text(attributes.title)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.inkMuted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}

/// The time left in a timed step, or the time so far in a step the athlete ends. The system
/// keeps it running between updates. Once Kesta stops updating it, no time is shown.
private struct StepClock: View {
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if isStale {
            Text(verbatim: "--:--")
                .accessibilityLabel(Text("Time unknown"))
        } else if let paused = state.pausedSeconds {
            Text(Duration.seconds(paused), format: .time(pattern: .minuteSecond))
        } else if state.isFinished {
            Text("Done")
        } else if let end = state.stepEnd {
            Text(timerInterval: state.stepStart...end, countsDown: true)
        } else {
            Text(timerInterval: state.stepStart...Date.distantFuture, countsDown: false)
        }
    }
}

private struct NextLine: View {
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if isStale {
                Text("Open Kesta to continue")
                    .foregroundStyle(Color.ink)
            } else if state.isPaused {
                Text("Paused")
                    .foregroundStyle(Color.ink)
            } else if let next = state.next {
                Text("Next  \(Text(next).foregroundStyle(Color.ink))")
                    .foregroundStyle(Color.inkMuted)
            } else if !state.isFinished {
                Text("Last step")
                    .foregroundStyle(Color.inkMuted)
            }
        }
        .font(.system(.caption, design: .monospaced))
        .lineLimit(1)
    }
}

/// The session's steps as bars, tall as their effort, with the current one in the signal colour.
private struct StepStrip: View {
    let bars: [SessionActivityAttributes.Bar]
    let current: Int
    let isFinished: Bool
    var isPaused = false

    var body: some View {
        Canvas { context, size in
            let total = bars.map(\.weight).reduce(0, +)
            guard total > 0 else { return }
            let gap: CGFloat = bars.count > 30 ? 1 : 2
            let usable = size.width - gap * CGFloat(max(bars.count - 1, 0))
            var x: CGFloat = 0
            for (index, bar) in bars.enumerated() {
                let width = max(usable * bar.weight / total, 1)
                // The app's effort heights (EffortLevel.profileHeight), recovery to very hard.
                let heights: [CGFloat] = [0.28, 0.42, 0.6, 0.82, 1]
                let height = size.height * heights[min(max(bar.effort, 0), 4)]
                let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
                let color: Color = if isFinished || index < current {
                    Color.inkFaint.opacity(0.5)
                } else if index == current {
                    isPaused ? Color.ink : Color.signal
                } else {
                    Self.color(for: bar.effort)
                }
                let radius = min(size.height > 18 ? 2 : 1.5, width / 2)
                context.fill(Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: 0.5, bottomTrailing: 0.5, topTrailing: radius)), with: .color(color))
                x += width + gap
            }
        }
        .accessibilityHidden(true)
    }

    static func color(for effort: Int) -> Color {
        switch effort {
        case 0: .effortRecovery
        case 1: .effortEasy
        case 2: .effortSteady
        case 3: .effortHard
        default: .effortVeryHard
        }
    }
}

#Preview("Lock Screen", as: .content, using: SessionActivityAttributes(title: "4 × 4 min", mode: "Indoor bike")) {
    SessionLiveActivity()
} contentStates: {
    SessionActivityAttributes.ContentState.preview(paused: false)
    SessionActivityAttributes.ContentState.preview(paused: true)
}

#Preview("Island", as: .dynamicIsland(.expanded), using: SessionActivityAttributes(title: "4 × 4 min", mode: "Indoor bike")) {
    SessionLiveActivity()
} contentStates: {
    SessionActivityAttributes.ContentState.preview(paused: false)
}

extension SessionActivityAttributes.ContentState {
    static func preview(paused: Bool) -> Self {
        let bars: [SessionActivityAttributes.Bar] = [.init(effort: 1, weight: 600)]
            + (0..<4).flatMap { _ in [SessionActivityAttributes.Bar(effort: 4, weight: 240), .init(effort: 0, weight: 180)] }
            + [.init(effort: 0, weight: 300)]
        return Self(step: "Rep 2 of 4", effort: "Very hard", isWork: true, stepStart: .now, stepEnd: .now + 200, pausedSeconds: paused ? 200 : nil, next: "Recover 3:00", bars: bars, current: 3, isFinished: false)
    }
}
