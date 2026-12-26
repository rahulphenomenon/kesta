import Foundation

/// A session drawn as bars: how far along each starts, how wide it is, and its effort. Pure
/// arithmetic, so every place that draws a session agrees and the longest one fits.
public enum SessionShape {
    /// The most bars a shape draws. Thirty-second intervals run to 77 steps; anything longer
    /// joins neighbours, which are too thin to tell apart by then.
    public static let maximumBars = 96

    /// A step the athlete ends has no set time; it's drawn as ten minutes.
    public static let openStepSeconds = 600

    public struct Bar: Hashable, Sendable {
        /// Where the bar starts and how wide it is, as fractions of the whole session.
        public var start: Double
        public var width: Double
        public var effort: EffortLevel
    }

    /// The bars for a session's steps, in order. Never more than `limit`, and their widths
    /// always add up to 1 (or there are none).
    public static func bars(for steps: [SessionStep], limit: Int = maximumBars) -> [Bar] {
        let drawn = steps
            .map { (seconds: $0.endsByAthlete ? openStepSeconds : $0.seconds, effort: $0.effort) }
            .filter { $0.seconds > 0 }
        let total = drawn.map(\.seconds).reduce(0, +)
        guard total > 0, limit > 0 else { return [] }

        let groupSize = (drawn.count + limit - 1) / limit
        var bars: [Bar] = []
        var elapsed = 0
        for start in stride(from: 0, to: drawn.count, by: groupSize) {
            let group = drawn[start..<min(start + groupSize, drawn.count)]
            let seconds = group.map(\.seconds).reduce(0, +)
            // Joined steps take the effort most of their time was spent at, the harder on a tie.
            let time = Dictionary(grouping: group, by: \.effort).mapValues { $0.map(\.seconds).reduce(0, +) }
            let effort = time.max { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }?.key ?? .recovery
            bars.append(Bar(start: Double(elapsed) / Double(total), width: Double(seconds) / Double(total), effort: effort))
            elapsed += seconds
        }
        return bars
    }
}
