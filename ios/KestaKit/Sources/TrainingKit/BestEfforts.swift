import Foundation

// Best efforts: the fastest time to cover a set distance anywhere inside an activity, from the
// distance and time measured along it. Nothing is estimated beyond the activity: a distance the
// activity didn't cover has no best effort.

/// The standard distances Kesta reports a best effort for.
public enum BestEffortDistance: String, CaseIterable, Codable, Sendable {
    case oneKilometre
    case oneMile
    case fiveKilometres
    case tenKilometres
    case halfMarathon
    case twentyKilometres
    case fortyKilometres

    public var meters: Double {
        switch self {
        case .oneKilometre: 1_000
        case .oneMile: 1_609.344
        case .fiveKilometres: 5_000
        case .tenKilometres: 10_000
        case .halfMarathon: 21_097.5
        case .twentyKilometres: 20_000
        case .fortyKilometres: 40_000
        }
    }

    /// The distances that mean something for a mode: road-race distances on foot, longer ones on
    /// a bike. Empty for modes GPS doesn't measure.
    public static func distances(for mode: CardioMode) -> [BestEffortDistance] {
        switch mode {
        case .outdoorRun, .walkHike: [.oneKilometre, .oneMile, .fiveKilometres, .tenKilometres, .halfMarathon]
        case .outdoorRide: [.tenKilometres, .twentyKilometres, .fortyKilometres]
        default: []
        }
    }
}

public enum BestEfforts {
    /// A point along an activity: metres covered so far, and when, in seconds on any clock.
    public struct Sample: Hashable, Sendable {
        public var distance: Double
        public var time: TimeInterval

        public init(distance: Double, time: TimeInterval) {
            self.distance = distance
            self.time = time
        }
    }

    /// The fastest stretch found for a distance.
    public struct Effort: Hashable, Sendable {
        public var distance: Double
        /// When the stretch started and ended, on the samples' clock.
        public var start: TimeInterval
        public var end: TimeInterval

        public var seconds: TimeInterval { end - start }
        /// Metres per second over the stretch.
        public var speed: Double { seconds > 0 ? distance / seconds : 0 }
    }

    /// The fastest time to cover `distance` metres anywhere in the activity, or `nil` when the
    /// activity never covered it.
    ///
    /// Between samples the athlete is taken to move at a steady speed, so a stretch can start or
    /// end between two samples. Samples may arrive in any order; samples at the same time keep the
    /// furthest distance, and a distance lower than an earlier one counts as no movement.
    public static func fastest(covering distance: Double, in samples: [Sample]) -> Effort? {
        let track = clean(samples)
        guard distance > 0, track.count > 1, let first = track.first, let last = track.last,
              last.distance - first.distance >= distance
        else { return nil }

        var best: Effort?
        func consider(start: TimeInterval, end: TimeInterval) {
            guard end > start else { return }
            if best.map({ end - start < $0.seconds }) ?? true {
                best = Effort(distance: distance, start: start, end: end)
            }
        }
        // Time against distance is piecewise linear, so the shortest stretch starts or ends on a
        // sample. Try every sample as a start and as an end.
        for sample in track {
            if sample.distance + distance <= last.distance {
                consider(start: leaving(sample.distance, track), end: reaching(sample.distance + distance, track))
            }
            if sample.distance - distance >= first.distance {
                consider(start: leaving(sample.distance - distance, track), end: reaching(sample.distance, track))
            }
        }
        return best
    }

    /// The best effort for each distance the activity covered.
    public static func fastest(covering distances: [Double], in samples: [Sample]) -> [Double: Effort] {
        var efforts: [Double: Effort] = [:]
        for distance in distances {
            efforts[distance] = fastest(covering: distance, in: samples)
        }
        return efforts
    }

    /// Sorted by time, one sample per time, distance never going down.
    static func clean(_ samples: [Sample]) -> [Sample] {
        let sorted = samples
            .filter { $0.distance.isFinite && $0.time.isFinite }
            .sorted { $0.time == $1.time ? $0.distance > $1.distance : $0.time < $1.time }
        var track: [Sample] = []
        track.reserveCapacity(sorted.count)
        for sample in sorted {
            if let previous = track.last {
                guard sample.time > previous.time else { continue }
                track.append(Sample(distance: max(sample.distance, previous.distance), time: sample.time))
            } else {
                track.append(sample)
            }
        }
        return track
    }

    /// The first moment the athlete reached `distance`.
    private static func reaching(_ distance: Double, _ track: [Sample]) -> TimeInterval {
        // The first sample at or past the distance.
        var low = 0, high = track.count - 1
        while low < high {
            let middle = (low + high) / 2
            if track[middle].distance >= distance { high = middle } else { low = middle + 1 }
        }
        guard low > 0 else { return track[0].time }
        return interpolate(distance, from: track[low - 1], to: track[low])
    }

    /// The last moment the athlete was still at `distance`, before moving on.
    private static func leaving(_ distance: Double, _ track: [Sample]) -> TimeInterval {
        // The last sample at or before the distance.
        var low = 0, high = track.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if track[middle].distance <= distance { low = middle } else { high = middle - 1 }
        }
        guard low < track.count - 1 else { return track[low].time }
        return interpolate(distance, from: track[low], to: track[low + 1])
    }

    private static func interpolate(_ distance: Double, from a: Sample, to b: Sample) -> TimeInterval {
        let span = b.distance - a.distance
        guard span > 0 else { return a.time }
        let fraction = min(max((distance - a.distance) / span, 0), 1)
        return a.time + fraction * (b.time - a.time)
    }
}
