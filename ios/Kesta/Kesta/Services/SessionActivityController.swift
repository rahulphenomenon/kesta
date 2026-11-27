import ActivityKit
import Foundation
import os
import SessionKit
import TrainingKit

/// The session's Live Activity: on the Lock Screen and in the Dynamic Island while it runs.
///
/// The activity carries dates, so the system runs the clock; Kesta updates it only when the
/// step changes, the session pauses or resumes, or the rules change the rest of the session.
@MainActor
final class SessionActivityController {
    /// The running activity's ID. `Activity` isn't `Sendable`, so each change looks it up.
    private var activityID: String?
    /// The demo speed, so the clock on the Lock Screen matches the session's.
    private let speed: Double
    private let logger = Logger(subsystem: "app.kesta", category: "LiveActivity")

    init(speed: Double) {
        self.speed = speed
    }

    /// Ends activities left by a session the app didn't get to finish.
    nonisolated static func endLeftovers() async {
        for activity in ActivityKit.Activity<SessionActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    func start(session: PlannedSession, engine: SessionEngine) {
        guard activityID == nil else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            logger.notice("Live Activities are off for Kesta")
            return
        }
        let attributes = SessionActivityAttributes(
            title: String(localized: SessionCopy.name(for: session)),
            mode: String(localized: session.mode.name)
        )
        do {
            activityID = try ActivityKit.Activity.request(attributes: attributes, content: content(engine)).id
            logger.notice("Live Activity started")
        } catch {
            logger.error("Couldn't start the Live Activity: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func update(_ engine: SessionEngine) {
        guard let activityID else { return }
        let content = content(engine)
        Task { await Self.update(activityID, to: content) }
    }

    /// Shows the session as done for a moment, then clears it.
    func end(_ engine: SessionEngine) {
        guard let activityID else { return }
        self.activityID = nil
        let content = content(engine)
        Task { await Self.end(activityID, with: content, dismissalPolicy: .after(.now + 60)) }
    }

    /// Clears it at once, for a session that's thrown away.
    func cancel() {
        guard let activityID else { return }
        self.activityID = nil
        Task { await Self.end(activityID, with: nil, dismissalPolicy: .immediate) }
    }

    private nonisolated static func update(_ id: String, to content: ActivityContent<SessionActivityAttributes.ContentState>) async {
        for activity in ActivityKit.Activity<SessionActivityAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }

    private nonisolated static func end(_ id: String, with content: ActivityContent<SessionActivityAttributes.ContentState>?, dismissalPolicy: ActivityUIDismissalPolicy) async {
        for activity in ActivityKit.Activity<SessionActivityAttributes>.activities where activity.id == id {
            await activity.end(content, dismissalPolicy: dismissalPolicy)
        }
    }

    private func content(_ engine: SessionEngine) -> ActivityContent<SessionActivityAttributes.ContentState> {
        ActivityContent(state: state(engine), staleDate: nil)
    }

    private func state(_ engine: SessionEngine) -> SessionActivityAttributes.ContentState {
        let now = Date.now
        let step = engine.current ?? engine.steps.last
        let index = min(engine.index, engine.steps.count - 1)
        let rep = engine.rep(at: index)
        let shown = engine.remaining ?? engine.stepElapsed
        var next: String?
        if let following = engine.next {
            let title = String(localized: SessionCues.title(step: following, rep: engine.rep(at: index + 1)))
            next = following.endsByAthlete ? title : "\(title) \(Duration.seconds(following.seconds).formatted(.time(pattern: .minuteSecond)))"
        }
        return SessionActivityAttributes.ContentState(
            step: step.map { String(localized: SessionCues.title(step: $0, rep: rep)) } ?? "",
            effort: step.map { String(localized: $0.effort.name) } ?? "",
            isWork: step.map { $0.role == .work && $0.effort.isHard } ?? false,
            stepStart: now.addingTimeInterval(-engine.stepElapsed / speed),
            stepEnd: engine.remaining.map { now.addingTimeInterval($0 / speed) },
            pausedSeconds: engine.isPaused ? Int(shown.rounded(engine.remaining == nil ? .down : .up)) : nil,
            next: next,
            bars: engine.steps.map { SessionActivityAttributes.Bar(effort: $0.effort.rawValue - 1, weight: Double($0.endsByAthlete ? 600 : $0.seconds)) },
            current: index,
            isFinished: engine.isFinished
        )
    }
}
