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
            LockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.ground)
                .activitySystemActionForegroundColor(Color.ink)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.step)
                            .font(.system(.subheadline, design: .monospaced, weight: .medium))
                            .foregroundStyle(state.isWork ? Color.signal : .secondary)
                        Text(state.effort)
                            .font(.title3.weight(.semibold))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StepClock(state: state)
                        .font(.system(size: 34, weight: .light, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        StepStrip(bars: state.bars, current: state.current, isFinished: state.isFinished)
                            .frame(height: 14)
                        NextLine(state: state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Text(state.isFinished ? "Done" : state.step)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .foregroundStyle(state.isWork ? Color.signal : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } compactTrailing: {
                StepClock(state: state)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 52)
            } minimal: {
                if let end = state.stepEnd, !state.isPaused, !state.isFinished {
                    ProgressView(timerInterval: state.stepStart...end, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                    .tint(state.isWork ? Color.signal : Color.ink)
                } else {
                    Image(systemName: state.isPaused ? "pause.fill" : "figure.run")
                        .foregroundStyle(state.isWork ? Color.signal : .primary)
                }
            }
            .keylineTint(state.isWork ? Color.signal : Color.ink)
        }
    }
}

private struct LockScreenView: View {
    let attributes: SessionActivityAttributes
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.isFinished ? "Session done" : state.step)
                        .font(.system(.subheadline, design: .monospaced, weight: .medium))
                        .foregroundStyle(state.isWork ? Color.signal : Color.inkMuted)
                    Text(state.isFinished ? attributes.title : state.effort)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.ink)
                }
                Spacer()
                if !state.isFinished {
                    StepClock(state: state)
                        .font(.system(size: 44, weight: .light, design: .monospaced))
                        .foregroundStyle(state.isPaused ? Color.inkMuted : Color.ink)
                        .multilineTextAlignment(.trailing)
                }
            }
            StepStrip(bars: state.bars, current: state.current, isFinished: state.isFinished)
                .frame(height: 18)
            HStack {
                NextLine(state: state)
                Spacer()
                Text(attributes.title)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.inkMuted)
            }
        }
        .padding(16)
    }
}

/// The time left in a timed step, or the time so far in a step the athlete ends. The system
/// keeps it running between updates.
private struct StepClock: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        if let paused = state.pausedSeconds {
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

    var body: some View {
        Group {
            if state.isPaused {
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

    var body: some View {
        Canvas { context, size in
            let total = bars.map(\.weight).reduce(0, +)
            guard total > 0 else { return }
            let gap: CGFloat = bars.count > 30 ? 1 : 2
            let usable = size.width - gap * CGFloat(max(bars.count - 1, 0))
            var x: CGFloat = 0
            for (index, bar) in bars.enumerated() {
                let width = max(usable * bar.weight / total, 1)
                let height = size.height * (0.3 + 0.175 * CGFloat(bar.effort))
                let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
                let color: Color = if isFinished || index < current {
                    Color.inkFaint.opacity(0.5)
                } else if index == current {
                    Color.signal
                } else {
                    Self.color(for: bar.effort)
                }
                context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, width / 2)), with: .color(color))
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
