import ActivityKit
import Foundation

/// A session on the Lock Screen and in the Dynamic Island. Shared by the app, which starts and
/// updates it, and the widget extension, which draws it.
///
/// Times are dates, so the system counts down on its own between updates; the app updates the
/// activity only when the step changes, the session pauses or resumes, or the plan changes.
nonisolated struct SessionActivityAttributes: ActivityAttributes {
    /// The session's name: "4 × 4 min", "Long aerobic".
    var title: String
    /// "Running outdoors".
    var mode: String

    struct ContentState: Codable, Hashable {
        /// "Rep 2 of 4", "Recover", "Warm-up", "Test".
        var step: String
        /// "Very hard".
        var effort: String
        /// Hard work: drawn in the signal colour.
        var isWork: Bool
        /// When the step started and, for a timed step, when it ends. A step the athlete ends has
        /// no end, and counts up.
        var stepStart: Date
        var stepEnd: Date?
        /// While paused, the time shown, held still.
        var pausedSeconds: Int?
        /// "Recover 2:00", or nil for the last step.
        var next: String?
        /// Each step's effort (0 recovery … 4 very hard) and share of the session, for the strip.
        var bars: [Bar]
        var current: Int
        var isFinished: Bool

        var isPaused: Bool { pausedSeconds != nil }
    }

    struct Bar: Codable, Hashable {
        var effort: Int
        var weight: Double
    }
}
