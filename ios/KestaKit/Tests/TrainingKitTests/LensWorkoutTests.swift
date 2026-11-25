import Foundation
import Testing
@testable import TrainingKit

/// The planned session → SPECS Lens workout mapping (docs/ARCHITECTURE.md §6). Safety-relevant:
/// the Lens shows zones from exactly these levels and this HRmax.
@Suite("Lens workout mapping")
struct LensWorkoutTests {
    /// Wednesday, 25 November 2026, 00:00 UTC.
    static let today = Date(timeIntervalSince1970: 1_795_564_800)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func profile(hrMax: Measured<Int>? = nil, health: HealthScreen = HealthScreen(), birthYear: Int = 1990) -> AthleteProfile {
        AthleteProfile(
            goal: .getFitter,
            modes: [.indoorBike, .elliptical, .treadmill],
            current: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate),
            birthYear: birthYear,
            sex: .female,
            weightKg: 62,
            heightCm: 168,
            hrMax: hrMax,
            availability: Availability(weekdays: [2, 4, 6], maxSessionMinutes: 60),
            health: health
        )
    }

    static func session(_ structure: SessionStructure, archetype: Archetype = .norwegian4x4, mode: CardioMode = .indoorBike, daysFromToday: Int = 0, status: PlannedStatus = .planned, benchmark: BenchmarkTest? = nil) -> PlannedSession {
        PlannedSession(
            date: calendar.date(byAdding: .day, value: daysFromToday, to: today)!,
            archetype: archetype,
            mode: mode,
            structure: structure,
            status: status,
            benchmark: benchmark
        )
    }

    func workout(_ session: PlannedSession, profile: AthleteProfile = profile(), title: String = "4 × 4 min") throws -> LensWorkout {
        try TrainingRules.lensWorkout(for: session, profile: profile, title: title, on: Self.today).get()
    }

    @Test("Machines map to the Lens's three stations")
    func machineMap() {
        #expect(LensMachine(mode: .indoorBike) == .bike)
        #expect(LensMachine(mode: .airBike) == .bike)
        #expect(LensMachine(mode: .elliptical) == .crossTrainer)
        #expect(LensMachine(mode: .treadmill) == .treadmill)
        for mode in [CardioMode.outdoorRun, .outdoorRide, .rower, .skiErg, .walkHike, .swim] {
            #expect(LensMachine(mode: mode) == nil)
        }
    }

    @Test("A 4 × 4 maps step for step: roles to kinds, effort to both levels, time only")
    func fourByFour() throws {
        let session = Self.session(SessionBuilder.norwegian4x4(reps: 4))
        let lens = try workout(session)
        let steps = session.structure.steps

        #expect(lens.machine == .bike)
        #expect(lens.archetype == "norwegian_4x4")
        #expect(lens.title == "4 × 4 min")
        #expect(lens.plannedSessionID == session.id)
        #expect(lens.intervals.count == steps.count)
        for (interval, step) in zip(lens.intervals, steps) {
            #expect(interval.durationSec == step.seconds)
            #expect(interval.lowLevel == step.effort.rawValue)
            #expect(interval.highLevel == step.effort.rawValue)
        }
        let kinds = lens.intervals.map(\.kind)
        #expect(kinds.first == .warmup)
        #expect(kinds.last == .cooldown)
        #expect(kinds.filter { $0 == .work }.count == 4)
        #expect(kinds.filter { $0 == .rest }.count == 3)
        #expect(lens.intervals.filter { $0.kind == .work }.allSatisfy { $0.lowLevel == 4 && $0.durationSec == 240 })
        #expect(lens.intervals.filter { $0.kind == .work }.map(\.name) == ["Work 1", "Work 2", "Work 3", "Work 4"])
        #expect(lens.intervals.filter { $0.kind == .rest }.map(\.name) == ["Rest 1", "Rest 2", "Rest 3"])
    }

    @Test("Every role maps to its Lens kind")
    func roleKinds() throws {
        let structure = SessionStructure([
            .step(.minutes(.warmUp, 5, .easy)),
            .step(.minutes(.work, 4, .hard)),
            .step(.minutes(.recovery, 3, .recovery)),
            .step(.minutes(.coolDown, 5, .recovery)),
        ])
        let lens = try workout(Self.session(structure))
        #expect(lens.intervals.map(\.kind) == [.warmup, .work, .rest, .cooldown])
        #expect(lens.intervals.map(\.lowLevel) == [2, 4, 1, 1])
    }

    @Test("A step over an hour splits into equal parts of an hour or less")
    func splitsLongSteps() throws {
        let structure = SessionStructure([.step(.minutes(.work, 90, .easy))])
        let lens = try workout(Self.session(structure, archetype: .longAerobic, mode: .elliptical), title: "Long aerobic")
        #expect(lens.machine == .crossTrainer)
        #expect(lens.intervals.map(\.durationSec) == [2700, 2700])
        #expect(lens.intervals.allSatisfy { $0.kind == .work && $0.lowLevel == 2 && $0.highLevel == 2 })
        #expect(lens.intervals.map(\.durationSec).reduce(0, +) == 5400)

        #expect(TrainingRules.split(3600) == [3600])
        #expect(TrainingRules.split(3601) == [1801, 1800])
        #expect(TrainingRules.split(7201) == [2401, 2400, 2400])
        for seconds in [10, 3599, 3600, 3601, 5400, 10_801] {
            let parts = TrainingRules.split(seconds)
            #expect(parts.reduce(0, +) == seconds)
            #expect(parts.allSatisfy { TrainingRules.lensIntervalSeconds.contains($0) })
        }
    }

    @Test("Fitness tests, distance and open steps are never sent")
    func refusesUntimed() {
        for test in BenchmarkTest.allCases {
            let mode = test.modes.first { LensMachine(mode: $0) != nil } ?? .treadmill
            let result = TrainingRules.lensWorkout(for: Self.session(test.structure, archetype: .benchmark, mode: mode, benchmark: test), profile: Self.profile(), title: "Fitness test", on: Self.today)
            #expect(result == .failure(.notTimed))
        }
        let distance = SessionStructure([.step(.minutes(.warmUp, 5, .easy)), .step(SessionStep(.work, .distance(meters: 800), .hard))])
        #expect(TrainingRules.lensWorkout(for: Self.session(distance, archetype: .longIntervals), profile: Self.profile(), title: "800s", on: Self.today) == .failure(.notTimed))
        let open = SessionStructure([.step(SessionStep(.work, .open, .steady))])
        #expect(TrainingRules.lensWorkout(for: Self.session(open, archetype: .tempo), profile: Self.profile(), title: "Open", on: Self.today) == .failure(.notTimed))
    }

    @Test("Sessions the Lens can't run whole are refused, not trimmed")
    func refusesOutOfBounds() {
        // 3 sets of 13 × 30/15 is far more than 40 intervals.
        let ronnestad = Self.session(SessionBuilder.ronnestad30_15(repsPerSet: 13), archetype: .ronnestad30_15)
        guard case .failure(.tooManyIntervals(let count)) = TrainingRules.lensWorkout(for: ronnestad, profile: Self.profile(), title: "30/15", on: Self.today) else {
            Issue.record("Expected too many intervals")
            return
        }
        #expect(count > TrainingRules.lensMaxIntervals)

        let short = SessionStructure([.step(.seconds(.work, 8, .veryHard))])
        #expect(TrainingRules.lensWorkout(for: Self.session(short, archetype: .sprintIntervals), profile: Self.profile(), title: "Sprints", on: Self.today) == .failure(.stepTooShort(seconds: 8)))

        let outdoor = Self.session(SessionBuilder.norwegian4x4(reps: 4), mode: .outdoorRun)
        #expect(TrainingRules.lensWorkout(for: outdoor, profile: Self.profile(), title: "4 × 4 min", on: Self.today) == .failure(.noStation))

        let empty = Self.session(SessionStructure([]))
        #expect(TrainingRules.lensWorkout(for: empty, profile: Self.profile(), title: "Nothing", on: Self.today) == .failure(.empty))

        let impossible = Self.profile(hrMax: Measured(250, provenance: .measured(source: "typed"), recordedAt: Self.today))
        #expect(TrainingRules.lensWorkout(for: Self.session(SessionBuilder.norwegian4x4(reps: 4)), profile: impossible, title: "4 × 4 min", on: Self.today) == .failure(.heartRateMaxOutOfRange(250)))
    }

    @Test("A health flag caps the glasses too")
    func intensityCap() throws {
        let flagged = Self.profile(health: HealthScreen(chestPain: true))
        let lens = try workout(Self.session(SessionBuilder.norwegian4x4(reps: 4)), profile: flagged)
        #expect(lens.intervals.allSatisfy { $0.highLevel <= EffortLevel.steady.rawValue })
        let cleared = Self.profile(health: HealthScreen(chestPain: true, clearedByDoctor: true))
        #expect(try workout(Self.session(SessionBuilder.norwegian4x4(reps: 4)), profile: cleared).intervals.contains { $0.lowLevel == 4 })
    }

    @Test("HRmax is the measured value when there is one, otherwise the labelled Tanaka estimate")
    func heartRateMax() throws {
        let session = Self.session(SessionBuilder.norwegian4x4(reps: 4))
        let estimated = try workout(session, profile: Self.profile(birthYear: 1990))
        #expect(estimated.hrMaxBpm == Formulas.tanakaHRMax(age: 36))
        #expect(estimated.hrMaxSource == .estimated)

        let measured = try workout(session, profile: Self.profile(hrMax: Measured(191, provenance: .measured(source: "Apple Health"), recordedAt: Self.today)))
        #expect(measured.hrMaxBpm == 191)
        #expect(measured.hrMaxSource == .measured)

        let formula = try workout(session, profile: Self.profile(hrMax: Measured(185, provenance: .estimated(method: "Tanaka"), recordedAt: Self.today)))
        #expect(formula.hrMaxSource == .estimated)
    }

    @Test("Titles are trimmed to 40 characters")
    func title() throws {
        let long = String(repeating: "x", count: 60)
        #expect(try workout(Self.session(SessionBuilder.norwegian4x4(reps: 4)), title: "  \(long)  ").title.count == 40)
    }

    @Test("Every plannable session either fits the Lens's bounds or is refused")
    func bounds() {
        let structures: [(Archetype, SessionStructure)] = [
            (.easyAerobic, SessionBuilder.easyAerobic(minutes: 60)),
            (.longAerobic, SessionBuilder.longAerobic(minutes: 90)),
            (.tempo, SessionBuilder.tempo(reps: 3, workMinutes: 15, recoveryMinutes: 3)),
            (.norwegian4x4, SessionBuilder.norwegian4x4(reps: 4)),
            (.longIntervals, SessionBuilder.longIntervals(reps: 6, workMinutes: 5, recoveryMinutes: 3)),
            (.shortIntervals, SessionBuilder.shortIntervals(reps: 8, sets: 1)),
            (.shortIntervals, SessionBuilder.shortIntervals(reps: 20, sets: 2)),
            (.ronnestad30_15, SessionBuilder.ronnestad30_15(repsPerSet: 10)),
        ]
        for (archetype, structure) in structures {
            switch TrainingRules.lensWorkout(for: Self.session(structure, archetype: archetype), profile: Self.profile(), title: "Session", on: Self.today) {
            case .success(let lens):
                #expect((1...TrainingRules.lensMaxIntervals).contains(lens.intervals.count))
                #expect(lens.intervals.allSatisfy { TrainingRules.lensIntervalSeconds.contains($0.durationSec) && (1...5).contains($0.lowLevel) && $0.lowLevel <= $0.highLevel })
                #expect(lens.intervals.map(\.durationSec).reduce(0, +) == structure.totalSeconds)
            case .failure(let error):
                #expect(error == .tooManyIntervals(structure.steps.count))
            }
        }
    }

    @Test("The next session per machine: planned, from today, earliest first")
    func nextSession() {
        let missed = Self.session(SessionBuilder.norwegian4x4(reps: 4), daysFromToday: -1)
        let done = Self.session(SessionBuilder.norwegian4x4(reps: 3), daysFromToday: 0, status: .completed)
        let airBike = Self.session(SessionBuilder.norwegian4x4(reps: 2), mode: .airBike, daysFromToday: 3)
        let bike = Self.session(SessionBuilder.norwegian4x4(reps: 4), daysFromToday: 2)
        let elliptical = Self.session(SessionBuilder.easyAerobic(minutes: 30), archetype: .easyAerobic, mode: .elliptical, daysFromToday: 1)
        let block = TrainingBlock(
            goal: .getFitter,
            startDate: Self.today,
            level: .beginner,
            startingFitness: FitnessEstimate(vo2Max: 38, source: .nonExercise, measuredAt: Self.today),
            targetVO2Max: 41,
            weeks: [PlanWeek(index: 0, phase: .base, isLighter: false, sessions: [missed, done, elliptical, bike, airBike])]
        )
        let noon = Self.today.addingTimeInterval(12 * 3600)
        #expect(TrainingRules.nextLensSession(for: .bike, in: block, from: noon, calendar: Self.calendar)?.id == bike.id)
        #expect(TrainingRules.nextLensSession(for: .crossTrainer, in: block, from: noon, calendar: Self.calendar)?.id == elliptical.id)
        #expect(TrainingRules.nextLensSession(for: .treadmill, in: block, from: noon, calendar: Self.calendar) == nil)
    }
}
