import Foundation

// Personal records per machine: the longest, the farthest and the fastest, from finished
// workouts (Kesta's own and, with permission, Apple Health's). Each record is one real workout;
// nothing is estimated. Speed is shown the way each sport counts it: minutes per kilometre on
// foot, per 500 m on a rower or ski erg, per 100 m in the pool, km/h on a bike.

/// A finished workout, from any source.
public struct Activity: Identifiable, Hashable, Codable, Sendable {
    public enum Origin: Hashable, Codable, Sendable {
        case kesta
        /// Recorded by another app or device and read from Apple Health, with the source's name.
        case appleHealth(source: String)
    }

    public var id: String
    public var mode: CardioMode
    public var start: Date
    /// Moving time.
    public var seconds: Double
    /// Measured distance. `nil` when nothing measured it.
    public var meters: Double?
    public var origin: Origin

    public init(id: String, mode: CardioMode, start: Date, seconds: Double, meters: Double?, origin: Origin) {
        self.id = id
        self.mode = mode
        self.start = start
        self.seconds = seconds
        self.meters = meters
        self.origin = origin
    }

    /// Metres per second, when distance was measured.
    public var speed: Double? {
        guard let meters, meters > 0, seconds > 0 else { return nil }
        return meters / seconds
    }
}

/// How a sport states speed.
public enum PaceStyle: Hashable, Sendable {
    /// Time per kilometre.
    case perKilometre
    /// Time per 500 m, as rowers and ski ergs show it.
    case per500Metres
    /// Time per 100 m, as swimmers count it.
    case per100Metres
    /// Kilometres an hour.
    case kilometresPerHour

    public init(_ mode: CardioMode) {
        switch mode {
        case .outdoorRun, .treadmill, .walkHike, .elliptical: self = .perKilometre
        case .rower, .skiErg: self = .per500Metres
        case .swim: self = .per100Metres
        case .outdoorRide, .indoorBike, .airBike: self = .kilometresPerHour
        }
    }

    /// The pace distance in metres, `nil` for a speed.
    public var paceMeters: Double? {
        switch self {
        case .perKilometre: 1_000
        case .per500Metres: 500
        case .per100Metres: 100
        case .kilometresPerHour: nil
        }
    }

    /// Seconds per pace distance, or km/h, for a speed in metres per second.
    public func value(forSpeed speed: Double) -> Double {
        guard speed > 0 else { return 0 }
        if let paceMeters { return paceMeters / speed }
        return speed * 3.6
    }
}

/// The records for one machine.
public struct MachineRecords: Identifiable, Hashable, Sendable {
    public var mode: CardioMode
    public var longest: Activity?
    public var farthest: Activity?
    /// The best average speed over a workout long enough to count (`PersonalRecords.qualifies`).
    public var fastest: Activity?
    public var workouts: Int
    public var totalSeconds: Double
    /// `nil` when no workout on this machine measured distance.
    public var totalMeters: Double?

    public var id: CardioMode { mode }
    public var pace: PaceStyle { PaceStyle(mode) }
}

public enum PersonalRecords {
    /// The shortest workout that can hold a speed record, so a few minutes' warm-up never does.
    public static let minimumFastestSeconds: Double = 600

    /// The shortest distance that can hold a speed record, by how the sport counts pace.
    public static func minimumFastestMeters(for mode: CardioMode) -> Double {
        switch PaceStyle(mode) {
        case .perKilometre: 1_000
        case .per500Metres: 1_000
        case .per100Metres: 400
        case .kilometresPerHour: 5_000
        }
    }

    /// The fastest believable average speed, in m/s, so a GPS glitch or a mistyped distance
    /// can't become a record. Kesta's sanity limits, each above elite averages for that sport.
    public static func maximumSpeed(for mode: CardioMode) -> Double {
        switch mode {
        case .outdoorRun, .treadmill: 7
        case .walkHike: 4
        case .elliptical: 8
        case .rower, .skiErg: 7
        case .swim: 2.5
        case .outdoorRide, .indoorBike, .airBike: 20
        }
    }

    /// Whether an activity's distance is believable for its machine.
    public static func isPlausible(_ activity: Activity) -> Bool {
        guard let speed = activity.speed else { return true }
        return speed <= maximumSpeed(for: activity.mode)
    }

    /// Whether an activity can hold the speed record.
    public static func qualifies(_ activity: Activity) -> Bool {
        guard let meters = activity.meters, activity.speed != nil, isPlausible(activity) else { return false }
        return activity.seconds >= minimumFastestSeconds && meters >= minimumFastestMeters(for: activity.mode)
    }

    /// Records for every machine with at least one workout, most-used first.
    public static func records(for activities: [Activity]) -> [MachineRecords] {
        let byMode = Dictionary(grouping: activities.filter { $0.seconds > 0 }) { $0.mode }
        return byMode.map { mode, group in
            let measured = group.filter { $0.meters != nil && isPlausible($0) }
            // Ties go to the earlier workout: it got there first.
            func earlier(_ a: Activity, _ b: Activity) -> Bool { a.start < b.start }
            let longest = group.max { $0.seconds == $1.seconds ? !earlier($0, $1) : $0.seconds < $1.seconds }
            let farthest = measured.max { ($0.meters ?? 0) == ($1.meters ?? 0) ? !earlier($0, $1) : ($0.meters ?? 0) < ($1.meters ?? 0) }
            let fastest = group.filter(qualifies).max { ($0.speed ?? 0) == ($1.speed ?? 0) ? !earlier($0, $1) : ($0.speed ?? 0) < ($1.speed ?? 0) }
            return MachineRecords(
                mode: mode,
                longest: longest,
                farthest: farthest,
                fastest: fastest,
                workouts: group.count,
                totalSeconds: group.map(\.seconds).reduce(0, +),
                totalMeters: measured.isEmpty ? nil : measured.compactMap(\.meters).reduce(0, +)
            )
        }
        .sorted { $0.totalSeconds == $1.totalSeconds ? $0.mode.rawValue < $1.mode.rawValue : $0.totalSeconds > $1.totalSeconds }
    }

    /// How many records were set on or after `date`: the records list's "new since" count.
    public static func recordsSet(since date: Date, in records: [MachineRecords]) -> Int {
        records.flatMap { [$0.longest, $0.farthest, $0.fastest] }.compactMap { $0 }.filter { $0.start >= date }.count
    }
}

// MARK: - Easy and hard minutes

/// Minutes at each part of the intensity scale over a week: the 80/20 split (docs/TRAINING.md §3)
/// counts Recovery to Steady as easy, Hard and Very hard as hard.
public struct IntensitySplit: Hashable, Sendable {
    public var easySeconds: Int
    public var hardSeconds: Int

    public init(easySeconds: Int = 0, hardSeconds: Int = 0) {
        self.easySeconds = easySeconds
        self.hardSeconds = hardSeconds
    }

    public var totalSeconds: Int { easySeconds + hardSeconds }

    /// The share of time that was easy, 0–1. `nil` with no time.
    public var easyShare: Double? {
        totalSeconds > 0 ? Double(easySeconds) / Double(totalSeconds) : nil
    }

    /// The time done in a session, by the effort each step asked for. Skipped steps don't count.
    public static func of(_ record: SessionRecord) -> IntensitySplit {
        var split = IntensitySplit()
        for step in record.steps where !step.skipped {
            if step.effort.isHard { split.hardSeconds += step.actualSeconds } else { split.easySeconds += step.actualSeconds }
        }
        return split
    }

    public static func + (lhs: IntensitySplit, rhs: IntensitySplit) -> IntensitySplit {
        IntensitySplit(easySeconds: lhs.easySeconds + rhs.easySeconds, hardSeconds: lhs.hardSeconds + rhs.hardSeconds)
    }
}

// MARK: - Measured trends

/// A daily health measurement over time, such as resting heart rate or heart-rate recovery.
public enum MeasuredTrend {
    public struct Sample: Hashable, Sendable {
        public var date: Date
        public var value: Double

        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    /// The average of the last 28 days against the 28 days before, so a single morning reading
    /// doesn't read as a change. `nil` without at least `minimumSamples` in each window.
    public struct Change: Hashable, Sendable {
        public var recent: Double
        public var earlier: Double
        public var difference: Double { recent - earlier }
    }

    public static let windowDays = 28
    public static let minimumSamples = 5

    public static func change(in samples: [Sample], now: Date = .now) -> Change? {
        let day = 86_400.0
        let recentStart = now.addingTimeInterval(-Double(windowDays) * day)
        let earlierStart = now.addingTimeInterval(-Double(windowDays * 2) * day)
        let recent = samples.filter { $0.date > recentStart && $0.date <= now }.map(\.value)
        let earlier = samples.filter { $0.date > earlierStart && $0.date <= recentStart }.map(\.value)
        guard recent.count >= minimumSamples, earlier.count >= minimumSamples else { return nil }
        return Change(recent: recent.reduce(0, +) / Double(recent.count), earlier: earlier.reduce(0, +) / Double(earlier.count))
    }

    /// One average per week, oldest first, for a small chart. Weeks without samples are left out.
    public static func weekly(_ samples: [Sample], weeks: Int, now: Date = .now, calendar: Calendar = .current) -> [Sample] {
        let today = calendar.startOfDay(for: now)
        return (0..<weeks).reversed().compactMap { back -> Sample? in
            guard let end = calendar.date(byAdding: .day, value: 1 - back * 7, to: today),
                  let start = calendar.date(byAdding: .day, value: -7, to: end)
            else { return nil }
            let values = samples.filter { $0.date >= start && $0.date < end }.map(\.value)
            guard !values.isEmpty else { return nil }
            return Sample(date: start, value: values.reduce(0, +) / Double(values.count))
        }
    }
}
