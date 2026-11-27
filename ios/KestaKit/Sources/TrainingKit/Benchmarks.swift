import Foundation

// Fitness tests (docs/TRAINING.md §5). Each test has a protocol the session runs, the result
// the athlete enters or the session measures, and a published formula that turns the result
// into a VO2 max estimate, labelled with the test as its source.

extension BenchmarkTest {
    /// The machines each test can be done on.
    public var modes: [CardioMode] {
        switch self {
        case .cooper12Minute, .oneAndHalfMile: [.outdoorRun, .treadmill]
        case .rockportWalk: [.walkHike, .treadmill, .outdoorRun]
        case .cyclingRamp: [.indoorBike, .airBike]
        }
    }

    /// Whether the test pushes to a maximal effort. Only the walk test is allowed while
    /// intensity is capped for health (§6).
    public var isMaximal: Bool { self != .rockportWalk }

    /// The test's session: a warm-up, the test itself, and a cool-down.
    public var structure: SessionStructure {
        switch self {
        case .cooper12Minute:
            SessionStructure([.step(.minutes(.warmUp, 10, .easy)), .step(.minutes(.work, 12, .veryHard)), .step(.minutes(.coolDown, 5, .recovery))])
        case .oneAndHalfMile:
            SessionStructure([.step(.minutes(.warmUp, 10, .easy)), .step(SessionStep(.work, .distance(meters: 2414), .veryHard)), .step(.minutes(.coolDown, 5, .recovery))])
        case .rockportWalk:
            SessionStructure([.step(.minutes(.warmUp, 5, .easy)), .step(SessionStep(.work, .distance(meters: 1609), .steady)), .step(.minutes(.coolDown, 5, .recovery))])
        case .cyclingRamp:
            SessionStructure([.step(.minutes(.warmUp, 10, .easy)), .step(SessionStep(.work, .open, .veryHard)), .step(.minutes(.coolDown, 5, .recovery))])
        }
    }

    /// Minutes the test takes, counting a typical time for open and distance steps.
    public var typicalMinutes: Int {
        switch self {
        case .cooper12Minute: 27
        case .oneAndHalfMile: 28
        case .rockportWalk: 27
        case .cyclingRamp: 30
        }
    }

    /// The test that suits these machines best, honouring a health cap.
    public static func preferred(for modes: Set<CardioMode>, capped: Bool) -> BenchmarkTest {
        if capped { return .rockportWalk }
        if modes.contains(.outdoorRun) || modes.contains(.treadmill) { return .cooper12Minute }
        if modes.contains(.indoorBike) || modes.contains(.airBike) { return .cyclingRamp }
        return .rockportWalk
    }

    /// The tests open to this athlete. The walk test is always possible.
    public static func available(for modes: Set<CardioMode>, capped: Bool) -> [BenchmarkTest] {
        if capped { return [.rockportWalk] }
        let suited = allCases.filter { !Set($0.modes).isDisjoint(with: modes) }
        return suited.contains(.rockportWalk) ? suited : suited + [.rockportWalk]
    }

    /// The machine the test is planned on, from the athlete's machines.
    public func mode(from modes: Set<CardioMode>) -> CardioMode {
        self.modes.first(where: modes.contains) ?? self.modes[0]
    }
}

/// What a test measured.
public enum BenchmarkResult: Hashable, Codable, Sendable {
    case cooper(distanceMeters: Double)
    case oneAndHalfMile(minutes: Double)
    case rockport(minutes: Double, endHeartRate: Int)
    case ramp(peakWatts: Double)

    /// The VO2 max estimate, or `nil` when the result is outside the range the formula was
    /// built on (a mistyped value must never become the athlete's fitness).
    public func vo2Max(for profile: AthleteProfile, on date: Date, calendar: Calendar = .current) -> Double? {
        let value: Double
        switch self {
        case .cooper(let meters):
            guard (800...5000).contains(meters) else { return nil }
            value = Formulas.cooperVO2Max(distanceMeters: meters)
        case .oneAndHalfMile(let minutes):
            guard (7...30).contains(minutes) else { return nil }
            value = Formulas.oneAndHalfMileVO2Max(timeMinutes: minutes)
        case .rockport(let minutes, let heartRate):
            guard (8...35).contains(minutes), (60...220).contains(heartRate) else { return nil }
            value = Formulas.rockportVO2Max(weightKg: profile.weightKg, age: profile.age(on: date, calendar: calendar), sex: profile.sex, timeMinutes: minutes, heartRateEnd: heartRate)
        case .ramp(let watts):
            guard (50...700).contains(watts) else { return nil }
            value = Formulas.rampTestVO2Max(maximalAerobicPowerWatts: watts, weightKg: profile.weightKg)
        }
        return (15...90).contains(value) ? value : nil
    }

    public var test: BenchmarkTest {
        switch self {
        case .cooper: .cooper12Minute
        case .oneAndHalfMile: .oneAndHalfMile
        case .rockport: .rockportWalk
        case .ramp: .cyclingRamp
        }
    }
}

extension PlannedSession {
    /// Minutes to show: a test's typical length, since its test step has no set time.
    public var displayMinutes: Int { benchmark?.typicalMinutes ?? structure.totalMinutes }
}

extension SessionStep {
    /// Whether the athlete ends this step (a distance or open step) rather than the clock.
    public var endsByAthlete: Bool {
        if case .time = measure { false } else { true }
    }
}
