import CoachKit
import Foundation
import Observation
import SessionKit
import TrainingKit

/// Runs one session: the clock, the demo heart rate, voice cues, and mid-session adaptation.
/// The rules decide every change (`TrainingRules`); the coach only says it.
@MainActor
@Observable
final class LiveSessionModel {
    enum Phase: Equatable {
        case ready
        /// Three, two, one before the first step.
        case countdown(Int)
        case running
        case finished
    }

    /// A change the coach just announced.
    struct Announcement: Equatable {
        var line: String
        var source: CoachSource?
        var id = UUID()
    }

    let session: PlannedSession
    private(set) var engine: SessionEngine
    private(set) var phase: Phase = .ready
    private(set) var heartRate: Int?
    private(set) var announcement: Announcement?
    private(set) var adaptations: [AdaptationRecord] = []
    /// Bumped on each haptic moment, for `.sensoryFeedback` triggers.
    private(set) var stepTick = 0
    private(set) var countdownTick = 0
    private(set) var adaptationTick = 0
    var cuesEnabled = true {
        didSet { speaker.isEnabled = cuesEnabled }
    }

    let hrMax: Int
    /// Whether HRmax was measured. Otherwise it's the Tanaka estimate, and zones say so.
    let hrMaxIsMeasured: Bool
    private var heart: DemoHeartRate
    private var monitor: AdaptationMonitor
    private var samples: [[Int]]
    private var series: [Int] = []
    private var sinceLastSample: TimeInterval = 0
    /// While true, events update state but nothing is spoken.
    private var quiet = false
    private var startedAt: Date?
    private let speed: Double
    private let coach: any Coach
    private let speaker = CueSpeaker()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var phrasing: Task<Void, Never>?

    init(session: PlannedSession, profile: AthleteProfile, coach: any Coach, speed: Double = 1, heartRunsHigh: Bool = true) {
        self.session = session
        self.coach = coach
        self.speed = speed
        let engine = SessionEngine(structure: session.structure)
        self.engine = engine
        let hrMax = profile.hrMax?.value ?? Formulas.tanakaHRMax(age: profile.age(on: .now))
        self.hrMax = hrMax
        hrMaxIsMeasured = profile.hrMax.map { if case .measured = $0.provenance { true } else { false } } ?? false
        heart = DemoHeartRate(hrMax: hrMax, runsHigh: heartRunsHigh)
        monitor = AdaptationMonitor(hrMax: hrMax)
        samples = Array(repeating: [], count: engine.steps.count)
    }

    // MARK: - Controls

    func begin() {
        guard phase == .ready else { return }
        speaker.isEnabled = cuesEnabled
        speaker.activate()
        // Load the on-device model now, so a mid-session line comes back quickly.
        Task { [coach] in await coach.prewarm() }
        loop = Task { [weak self] in
            for count in stride(from: 3, through: 1, by: -1) {
                self?.phase = .countdown(count)
                self?.countdownTick += 1
                self?.speaker.say(String(count), urgent: true)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            await self?.run()
        }
    }

    /// Stops the count-in and goes back to the start screen.
    func cancelCountdown() {
        guard case .countdown = phase else { return }
        loop?.cancel()
        phase = .ready
    }

    /// Whether the session has really started, so ending it should save what was done.
    var hasStarted: Bool { phase == .running || phase == .finished }

    func togglePause() {
        guard phase == .running else { return }
        if engine.isPaused {
            engine.resume()
            speaker.say(String(localized: "Resumed"), urgent: true)
        } else {
            engine.pause()
            speaker.say(String(localized: "Paused"), urgent: true)
        }
    }

    func skip() {
        guard phase == .running else { return }
        let finishing = engine.current
        handle(engine.skip(), finishing: finishing)
    }

    func end() {
        guard phase != .finished else { return }
        loop?.cancel()
        _ = engine.finish()
        finish()
    }

    /// The changes the athlete can choose when it feels too hard, in the rules' order.
    var tooHardOptions: [AdaptationChange] {
        guard monitor.canAdapt else { return [] }
        return [.shortenReps(percent: TrainingRules.shortenRepsPercent), .extendRecovery(seconds: TrainingRules.tooHardExtraSeconds)]
            .filter { TrainingRules.changes($0, steps: engine.steps, after: engine.index) }
    }

    func tooHard(_ change: AdaptationChange) {
        adapt(.tooHard, change: change)
    }

    // MARK: - The record

    func makeRecord() -> SessionRecord {
        let planned = session.structure.steps.filter { $0.seconds > 0 || $0.measure == .open }
        let steps = engine.steps.indices.compactMap { index -> StepResult? in
            let spent = Int(engine.spent[index].rounded())
            // Steps never reached aren't part of what was done.
            guard index <= engine.index || spent > 0 else { return nil }
            let readings = samples[index]
            return StepResult(
                role: engine.steps[index].role,
                effort: engine.steps[index].effort,
                plannedSeconds: planned[safe: index]?.seconds ?? engine.steps[index].seconds,
                actualSeconds: spent,
                skipped: engine.skipped[index],
                averageHeartRate: readings.isEmpty ? nil : readings.reduce(0, +) / readings.count,
                peakHeartRate: readings.max()
            )
        }
        return SessionRecord(
            plannedSessionID: session.id,
            archetype: session.archetype,
            mode: session.mode,
            startedAt: startedAt ?? .now,
            endedAt: .now,
            planned: session.structure,
            steps: steps,
            heartRate: series,
            heartRateProvenance: series.isEmpty ? nil : .demo,
            adaptations: adaptations,
            endedEarly: engine.endedEarly
        )
    }

    // MARK: - The loop

    private func run() async {
        phase = .running
        startedAt = .now
        stepTick += 1
        announce(step: 0)
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled, phase == .running {
            try? await Task.sleep(for: .milliseconds(100))
            let now = clock.now
            let elapsed = (now - last) / .seconds(1)
            last = now
            // After a gap (the app was in the background), catch up quietly and announce only
            // where the athlete is now, instead of replaying every cue at once.
            let catchingUp = elapsed > 2
            if catchingUp { quiet = true }
            tick(by: elapsed * speed)
            if catchingUp {
                quiet = false
                if phase == .running { announce(step: engine.index) }
            }
        }
    }

    private func tick(by seconds: TimeInterval) {
        guard !engine.isPaused else { return }
        var left = seconds
        while left > 0, phase == .running, let step = engine.current {
            let chunk = min(1, left)
            left -= chunk
            let index = engine.index
            heart.advance(by: chunk, step: step, secondsIntoStep: engine.stepElapsed, rep: engine.rep(at: index)?.number)
            let reading = heart.reading
            heartRate = reading
            samples[index].append(reading)
            sinceLastSample += chunk
            if sinceLastSample >= 5 {
                series.append(reading)
                sinceLastSample = 0
            }
            if let trigger = monitor.observe(bpm: reading, seconds: chunk, step: step, index: index) {
                adapt(trigger, change: AdaptationMonitor.change(for: trigger))
            }
            handle(engine.advance(by: chunk), finishing: step)
        }
    }

    private func handle(_ events: [SessionEvent], finishing step: SessionStep?) {
        for event in events {
            switch event {
            case .stepStarted(let index):
                stepTick += 1
                if let step, let trigger = monitor.recoveryEnded(step) {
                    adapt(trigger, change: AdaptationMonitor.change(for: trigger))
                }
                if !quiet { announce(step: index) }
            case .countdown(let seconds):
                guard !quiet else { continue }
                countdownTick += 1
                if engine.next?.role == .work || engine.current?.role == .work {
                    speaker.say(String(seconds), urgent: true)
                }
            case .halfway:
                if !quiet { speaker.say(String(localized: "Halfway.")) }
            case .finished:
                finish()
            }
        }
    }

    private func finish() {
        guard phase != .finished else { return }
        loop?.cancel()
        phrasing?.cancel()
        phase = .finished
        stepTick += 1
        speaker.say(String(localized: "That's the session done."), urgent: true)
        Task { [speaker] in
            try? await Task.sleep(for: .seconds(3))
            speaker.deactivate()
        }
    }

    private func adapt(_ trigger: AdaptationTrigger, change: AdaptationChange) {
        guard monitor.canAdapt, TrainingRules.changes(change, steps: engine.steps, after: engine.index) else { return }
        engine.replaceRemaining(with: TrainingRules.apply(change, to: engine.steps, after: engine.index))
        monitor.didAdapt()
        adaptationTick += 1
        let at = Int(engine.elapsed)
        let repsLeft = engine.steps.indices.filter { $0 > engine.index && engine.steps[$0].role == .work }.count
        let context = AdaptationContext(trigger: trigger, change: change, mode: session.mode, repsLeft: repsLeft)
        // The change is recorded now with the standard line; the coach's words replace it when
        // they arrive, so ending right away still keeps the change.
        let recordIndex = adaptations.count
        adaptations.append(AdaptationRecord(trigger: trigger, change: change, atSecond: at, line: SessionLines.adaptation(context)))
        announcement = Announcement(line: String(localized: "Adjusting the rest of your session…"), source: nil)
        phrasing?.cancel()
        phrasing = Task { [weak self, coach] in
            let result = await coach.phraseAdaptation(context)
            guard let self, !Task.isCancelled, self.phase == .running else { return }
            self.adaptations[recordIndex].line = result.value
            let shown = Announcement(line: result.value, source: result.source)
            self.announcement = shown
            self.speaker.say(result.value)
            // The line stays long enough to read at a glance, then gives the screen back.
            try? await Task.sleep(for: .seconds(20))
            if self.announcement == shown { self.announcement = nil }
        }
    }

    // MARK: - Spoken cues

    private func announce(step index: Int) {
        guard let step = engine.steps[safe: index] else { return }
        speaker.say(SessionCues.spoken(step: step, rep: engine.rep(at: index), next: engine.steps[safe: index + 1]), urgent: true)
    }
}

/// The words for each step, spoken and shown.
enum SessionCues {
    static func spoken(step: SessionStep, rep: (number: Int, total: Int)?, next: SessionStep?) -> String {
        let length = spokenLength(step.seconds)
        let effort = String(localized: step.effort.name).lowercased()
        switch step.role {
        case .work:
            if let rep {
                return String(localized: "Rep \(rep.number) of \(rep.total). \(length), \(effort).")
            }
            return String(localized: "\(length), \(effort).")
        case .recovery:
            return String(localized: "Recover. \(length), \(effort).")
        case .warmUp:
            return step.effort > .easy
                ? String(localized: "Pick up to \(effort) for \(length).")
                : String(localized: "Warm up. \(length), \(effort).")
        case .coolDown:
            return String(localized: "Cool down. \(length), \(effort).")
        }
    }

    static func spokenLength(_ seconds: Int) -> String {
        if seconds >= 60, seconds % 60 == 0 {
            return seconds == 60 ? String(localized: "One minute") : String(localized: "\(seconds / 60) minutes")
        }
        if seconds > 60 {
            return String(localized: "\(seconds / 60) minutes \(seconds % 60) seconds")
        }
        return String(localized: "\(seconds) seconds")
    }

    /// The step's name on screen: "Rep 2 of 4", "Recover", "Warm-up".
    static func title(step: SessionStep, rep: (number: Int, total: Int)?) -> LocalizedStringResource {
        switch step.role {
        case .work: rep.map { "Rep \($0.number) of \($0.total)" } ?? "Main set"
        case .recovery: "Recover"
        case .warmUp: step.effort > .easy ? "Pickup" : "Warm-up"
        case .coolDown: "Cool-down"
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
