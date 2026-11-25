import CoachKit
import CoreLocation
import Foundation
import HealthKit
import Observation
import SessionKit
import TrainingKit

/// Runs one session: the clock, heart rate, voice cues, and mid-session adaptation. The rules
/// decide every change (`TrainingRules`); the coach only says it.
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

    /// Where heart rate comes from in this session.
    enum HeartSource: Equatable {
        /// Kesta's simulator, for demos. Always labelled demo.
        case demo
        /// Heart-rate AirPods or a Bluetooth heart-rate strap, through an Apple Health workout.
        case health
        /// None: the session coaches by feel.
        case none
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
    /// Seconds of the session with no heart-rate reading, to stop waiting for one that won't come.
    private(set) var secondsWithoutReading: TimeInterval = 0
    private(set) var announcement: Announcement?
    private(set) var adaptations: [AdaptationRecord] = []
    /// Bumped on each haptic moment, for `.sensoryFeedback` triggers.
    private(set) var stepTick = 0
    private(set) var countdownTick = 0
    private(set) var adaptationTick = 0
    /// How much Kesta says: off, minimal or guided.
    var audio: AudioGuidance {
        didSet { speaker.isEnabled = audio != .off }
    }
    /// Heart-rate nudges, spoken and shown, at most one a minute.
    var heartAlertsOn: Bool
    /// What Kesta last said in guided mode, shown as a card so nothing is missed.
    private(set) var transcript: Transcript?
    /// A heart-rate nudge, shown with a way to mute them.
    private(set) var heartAlert: Transcript?
    /// Where this session sits in the athlete's training, for the opening line.
    let context: SessionScript.Context

    struct Transcript: Equatable {
        var line: String
        var id = UUID()
    }

    private(set) var heartSource: HeartSource
    /// The Apple Health workout for this session.
    enum HealthWorkout: Equatable {
        case none
        case recording
        case saving
        case saved
        case failed
    }
    private(set) var healthWorkout: HealthWorkout = .none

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
    private var endedAt: Date?
    private let speed: Double
    private let coach: any Coach
    private let speaker = CueSpeaker()
    private let haptics = SessionHaptics()
    private let liveActivity: SessionActivityController
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var phrasing: Task<Void, Never>?
    @ObservationIgnored private var recorder: WorkoutRecorder?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var stopping: Task<Void, Never>?
    private let health: HealthService?
    /// The coach's prepared voice for this session's cues, when there is one.
    let voice: CueVoice?
    /// GPS for an outdoor session: distance, pace and the route.
    let route: RouteTracker?
    /// Metres covered in each step, by GPS.
    private var stepDistances: [Double]
    private var stepStartDistance: Double = 0
    /// Seconds since the session was last written to the journal.
    @ObservationIgnored private var sinceJournal: TimeInterval = 0
    /// The step's time left at the last tick, to catch "ten seconds to the rep" and "one minute left".
    @ObservationIgnored private var lastRemaining: TimeInterval?
    /// Seconds the heart rate has been outside the zone this step, and when the last nudge came.
    @ObservationIgnored private var secondsAbove: TimeInterval = 0
    @ObservationIgnored private var secondsBelow: TimeInterval = 0
    @ObservationIgnored private var lastNudgeAt: TimeInterval?
    /// The step last announced, so catching up after a gap doesn't repeat it.
    @ObservationIgnored private var lastAnnounced: Int?
    /// The last measured reading and when it arrived. Older than `measuredFreshness`, it's stale.
    private var measured: (bpm: Int, at: ContinuousClock.Instant)?
    private static let measuredFreshness: Duration = .seconds(15)

    init(session: PlannedSession, profile: AthleteProfile, coach: any Coach, health: HealthService? = nil, voice: CueVoice? = nil, audio: AudioGuidance = .guided, heartAlerts: Bool = true, context: SessionScript.Context = .none, simulatedHeartRate: Bool = false, speed: Double = 1, heartRunsHigh: Bool = false) {
        self.session = session
        self.audio = audio
        self.heartAlertsOn = heartAlerts
        self.context = context
        self.coach = coach
        self.voice = voice
        self.speed = speed
        self.health = health
        heartSource = simulatedHeartRate ? .demo : (health?.access == .asked ? .health : .none)
        let engine = SessionEngine(structure: session.structure)
        self.engine = engine
        let hrMax = profile.hrMax?.value ?? Formulas.tanakaHRMax(age: profile.age(on: .now))
        self.hrMax = hrMax
        hrMaxIsMeasured = profile.hrMax.map { if case .measured = $0.provenance { true } else { false } } ?? false
        heart = DemoHeartRate(hrMax: hrMax, runsHigh: heartRunsHigh)
        monitor = AdaptationMonitor(hrMax: hrMax)
        samples = Array(repeating: [], count: engine.steps.count)
        stepDistances = Array(repeating: 0, count: engine.steps.count)
        route = session.mode.usesGPS ? RouteTracker() : nil
        liveActivity = SessionActivityController(speed: speed)
    }

    // MARK: - Controls

    /// Prepares the coach's voice for this session's cues while the athlete reads the start
    /// screen. Lines not ready in time use the iPhone's voice.
    func prepareVoice() async {
        guard let voice, audio != .off else { return }
        await voice.prepare(spokenLines)
    }

    /// Every line this session may say in the chosen audio mode, so the voice can be prepared.
    var spokenLines: [String] {
        var lines = SessionCues.fixedLines
        let shortened = TrainingRules.apply(.shortenReps(percent: TrainingRules.shortenRepsPercent), to: engine.steps, after: 0)
        for steps in [engine.steps, shortened] {
            for index in steps.indices {
                let line = audio == .guided ? SessionScript.stepStarts(at: index, in: steps) : SessionCues.spoken(at: index, in: steps)
                if let line { lines.append(line) }
                if audio == .guided, steps[index].role == .work {
                    lines.append(SessionScript.repComing(steps[index], rep: Self.rep(at: index, in: steps)))
                }
            }
        }
        if audio == .guided {
            let reps = engine.steps.filter { $0.role == .work }.count
            lines += [SessionScript.opening(context, steps: engine.steps, structure: session.structure), SessionScript.halfway, SessionScript.oneMinuteLeft]
            lines += (0...reps).map { SessionScript.finished(completed: $0, planned: reps) }
            lines += [SessionScript.Nudge.aboveZone, .aboveEasy, .belowZone].map(\.line)
        }
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }

    private static func rep(at index: Int, in steps: [SessionStep]) -> (number: Int, total: Int)? {
        let work = steps.indices.filter { steps[$0].role == .work }
        guard work.count > 1, let position = work.firstIndex(of: index) else { return nil }
        return (position + 1, work.count)
    }

    /// Says a line; in guided mode it also shows as a card.
    private func cue(_ line: String, urgent: Bool = false) {
        speaker.say(line, urgent: urgent)
        if audio == .guided { transcript = Transcript(line: line) }
    }

    /// Starts finding a GPS fix on the start screen of an outdoor session, and asks Apple Health
    /// for permission to save the route if it hasn't yet.
    func prepareLocation() async {
        guard let route else { return }
        route.prepare()
        if heartSource == .health, let health, health.needsRouteAccess {
            await health.requestAccess()
        }
    }

    func begin() {
        guard phase == .ready else { return }
        speaker.isEnabled = audio != .off
        if let voice { speaker.use(coachVoice: voice.files, lines: spokenLines) }
        speaker.activate()
        // Load the on-device model now, so a mid-session line comes back quickly.
        Task { [coach] in await coach.prewarm() }
        startRecording()
        loop = Task { [weak self] in
            for count in stride(from: 3, through: 1, by: -1) {
                self?.phase = .countdown(count)
                self?.countdownTick += 1
                self?.haptics.play(.countdown)
                self?.speaker.say(SessionCues.number(count), urgent: true)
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
        discardWorkout()
        phase = .ready
    }

    // MARK: - Apple Health

    /// Connects Apple Health from the start screen, then uses it for this session.
    func connectHealth() async {
        guard let health, heartSource == .none else { return }
        await health.requestAccess()
        if health.access == .asked { heartSource = .health }
    }

    /// Starts an Apple Health workout: it supplies measured heart rate when heart-rate AirPods or a Bluetooth strap
    /// are connected, keeps the session running with the phone locked, and saves the workout.
    /// Demo heart rate is never written to Health.
    private func startRecording(recovered: HKWorkoutSession? = nil) {
        // Only real sessions at real speed are recorded: a demo never reaches Apple Health.
        guard heartSource == .health, speed == 1, let health, health.canSaveWorkouts || health.access == .asked, recorder == nil,
              let recorder = recovered.map({ WorkoutRecorder(recovering: $0, store: health.store, mode: session.mode) })
                ?? (try? WorkoutRecorder(store: health.store, mode: session.mode))
        else { return }
        self.recorder = recorder
        healthWorkout = .recording
        Task { [weak self] in
            do {
                // A recovered workout is already collecting.
                if recovered == nil { try await recorder.start() }
            } catch {
                recorder.discard()
                // Only touch state if this is still the session's recorder.
                guard let self, self.recorder === recorder else { return }
                self.recorder = nil
                self.healthWorkout = .none
            }
        }
        listening = Task { [weak self] in
            for await bpm in recorder.heartRates {
                self?.measured = (bpm, ContinuousClock.now)
            }
        }
    }

    /// Saves the workout to Apple Health. Called once the athlete keeps the session.
    func saveWorkout() {
        guard let recorder else { return }
        self.recorder = nil
        listening?.cancel()
        healthWorkout = .saving
        let points = route?.route ?? []
        Task { [weak self, stopping] in
            await stopping?.value
            do {
                try await recorder.save(route: points)
                self?.healthWorkout = .saved
            } catch {
                self?.healthWorkout = .failed
            }
        }
    }

    /// Ends the workout without saving it, for a false start.
    func discardWorkout() {
        liveActivity.cancel()
        recorder?.discard()
        recorder = nil
        listening?.cancel()
        healthWorkout = .none
    }

    /// Whether the session has really started, so ending it should save what was done.
    var hasStarted: Bool { phase == .running || phase == .finished }

    func togglePause() {
        guard phase == .running else { return }
        if engine.isPaused {
            engine.resume()
            recorder?.resume()
            route?.isPaused = false
            liveActivity.update(engine)
            saveJournal()
            speaker.say(String(localized: "Resumed"), urgent: true)
        } else {
            engine.pause()
            recorder?.pause()
            route?.isPaused = true
            liveActivity.update(engine)
            saveJournal()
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
                peakHeartRate: readings.max(),
                distanceMeters: measuredDistance ? stepDistances[index] : nil
            )
        }
        return SessionRecord(
            plannedSessionID: session.id,
            archetype: session.archetype,
            mode: session.mode,
            startedAt: startedAt ?? .now,
            endedAt: endedAt ?? .now,
            planned: session.structure,
            steps: steps,
            heartRate: series,
            heartRateProvenance: series.isEmpty ? nil : (heartSource == .demo ? .demo : .measured(source: HealthService.provenanceSource)),
            adaptations: adaptations,
            endedEarly: engine.endedEarly,
            distanceMeters: measuredDistance ? route?.distance : nil
        )
    }

    /// Whether GPS measured this session. Without a fix, there's no distance at all, not zero.
    private var measuredDistance: Bool { (route?.route.count ?? 0) > 1 }

    /// Keeps the route on this phone for the session's map.
    func keepRoute(for record: SessionRecord) {
        guard let route, measuredDistance else { return }
        RouteStore.save(route.route.map(\.coordinate), for: record.id)
    }

    // MARK: - The loop

    private func run() async {
        phase = .running
        startedAt = .now
        route?.startRecording()
        liveActivity.start(session: session, engine: engine)
        stepTick += 1
        playStepHaptic()
        if audio == .guided {
            cue(SessionScript.opening(context, steps: engine.steps, structure: session.structure), urgent: true)
        }
        announce(step: 0, urgent: audio != .guided)
        saveJournal()
        await tickLoop()
    }

    private func tickLoop() async {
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
                if phase == .running, lastAnnounced != engine.index { announce(step: engine.index) }
            }
            sinceJournal += elapsed
            if sinceJournal >= 10, phase == .running { saveJournal() }
        }
    }

    private func tick(by seconds: TimeInterval) {
        guard !engine.isPaused else { return }
        var left = seconds
        while left > 0, phase == .running, let step = engine.current {
            let chunk = min(1, left)
            left -= chunk
            let index = engine.index
            if let reading = currentReading(step: step, chunk: chunk, index: index) {
                heartRate = reading
                samples[index].append(reading)
                sinceLastSample += chunk
                if sinceLastSample >= 5 {
                    series.append(reading)
                    sinceLastSample = 0
                }
                if let trigger = monitor.observe(bpm: reading, seconds: chunk, step: step, index: index) {
                    adapt(trigger, change: AdaptationMonitor.change(for: trigger))
                } else if !quiet {
                    checkHeartRate(reading, step: step, chunk: chunk)
                }
            } else {
                heartRate = nil
                secondsWithoutReading += chunk
            }
            handle(engine.advance(by: chunk), finishing: step)
            completeDistanceStep()
            if !quiet { guidedMoments() }
        }
    }

    /// Guided lines tied to the clock: ten seconds before a long rep, and a minute left in one.
    private func guidedMoments() {
        guard audio == .guided, phase == .running, let step = engine.current, let remaining = engine.remaining else {
            lastRemaining = nil
            return
        }
        defer { lastRemaining = remaining }
        guard let before = lastRemaining, before > remaining else { return }
        if before > 10, remaining <= 10, step.seconds >= 30, let next = engine.next, next.role == .work, next.seconds >= SessionCues.shortStep {
            cue(SessionScript.repComing(next, rep: engine.rep(at: engine.index + 1)))
        }
        if before > 60, remaining <= 60, step.role == .work, step.seconds >= 180 {
            cue(SessionScript.oneMinuteLeft)
        }
    }

    /// A nudge when heart rate stays out of the step's zone: above it in hard work, above easy in
    /// an easy step, or below it well into a long rep. At most one a minute.
    private func checkHeartRate(_ bpm: Int, step: SessionStep, chunk: TimeInterval) {
        guard heartAlertsOn else { return }
        let zone = step.effort.heartRateRange(hrMax: hrMax)
        let nudge: SessionScript.Nudge?
        if step.role == .work, step.effort.isHard {
            secondsAbove = bpm > zone.upperBound + 3 ? secondsAbove + chunk : 0
            secondsBelow = bpm < zone.lowerBound && engine.stepElapsed >= 90 ? secondsBelow + chunk : 0
            nudge = secondsAbove >= 20 ? .aboveZone : (secondsBelow >= 30 && step.seconds >= 180 ? .belowZone : nil)
        } else if step.role == .warmUp || (step.role == .work && !step.effort.isHard) {
            secondsAbove = bpm > zone.upperBound + 5 && engine.stepElapsed >= 120 ? secondsAbove + chunk : 0
            nudge = secondsAbove >= 30 ? .aboveEasy : nil
        } else {
            nudge = nil
        }
        guard let nudge, lastNudgeAt.map({ engine.elapsed - $0 >= 60 }) ?? true else { return }
        lastNudgeAt = engine.elapsed
        secondsAbove = 0
        secondsBelow = 0
        haptics.play(.alert)
        let shown = Transcript(line: nudge.line)
        heartAlert = shown
        if audio != .off { speaker.say(nudge.line, urgent: true) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if self?.heartAlert == shown { self?.heartAlert = nil }
        }
    }

    /// Stops heart-rate nudges for this session.
    func muteHeartAlerts() {
        heartAlertsOn = false
        heartAlert = nil
    }

    /// Metres covered in the current step so far.
    var stepDistance: Double? {
        guard let route, route.status == .ready || measuredDistance else { return nil }
        return route.distance - stepStartDistance
    }

    /// Ends a distance step once GPS has measured the distance.
    private func completeDistanceStep() {
        guard phase == .running, let step = engine.current, case .distance(let meters) = step.measure,
              let covered = stepDistance, covered >= Double(meters)
        else { return }
        handle(engine.skip(), finishing: step)
    }

    /// Closes the GPS distance of the step that just ended.
    private func closeStepDistance(_ index: Int) {
        guard let route, stepDistances.indices.contains(index) else { return }
        stepDistances[index] += route.distance - stepStartDistance
        stepStartDistance = route.distance
    }

    /// This second's heart rate: simulated in demo mode, the latest measured reading from Apple
    /// Health if it's fresh, or none. Nothing is ever made up for a missing reading.
    private func currentReading(step: SessionStep, chunk: TimeInterval, index: Int) -> Int? {
        switch heartSource {
        case .demo:
            heart.advance(by: chunk, step: step, secondsIntoStep: engine.stepElapsed, rep: engine.rep(at: index)?.number)
            return heart.reading
        case .health:
            // While catching up after a gap, one reading can't stand for seconds already past.
            guard !quiet, let measured, ContinuousClock.now - measured.at < Self.measuredFreshness else { return nil }
            return measured.bpm
        case .none:
            return nil
        }
    }

    private func handle(_ events: [SessionEvent], finishing step: SessionStep?) {
        for event in events {
            switch event {
            case .stepStarted(let index):
                closeStepDistance(index - 1)
                liveActivity.update(engine)
                saveJournal()
                stepTick += 1
                if let step, let trigger = monitor.recoveryEnded(step) {
                    adapt(trigger, change: AdaptationMonitor.change(for: trigger))
                }
                if !quiet {
                    playStepHaptic()
                    announce(step: index)
                }
            case .countdown(let seconds):
                guard !quiet else { continue }
                countdownTick += 1
                if engine.next?.role == .work || engine.current?.role == .work {
                    haptics.play(.countdown)
                    speaker.say(SessionCues.number(seconds), urgent: true)
                }
            case .halfway:
                if !quiet {
                    haptics.play(.halfway)
                    cue(audio == .guided ? SessionScript.halfway : String(localized: "Halfway."))
                }
            case .finished:
                finish()
            }
        }
    }

    private func finish(at end: Date = .now) {
        guard phase != .finished else { return }
        loop?.cancel()
        phrasing?.cancel()
        listening?.cancel()
        phase = .finished
        stepTick += 1
        endedAt = end
        closeStepDistance(min(engine.index, stepDistances.count - 1))
        route?.stop()
        liveActivity.end(engine)
        saveJournal(finished: true)
        let distance = measuredDistance ? route?.distance : nil
        if let recorder, let endedAt { stopping = Task { await recorder.stop(at: endedAt, distanceMeters: distance) } }
        if !quiet {
            haptics.play(.finished)
            let reps = engine.steps.indices.filter { engine.steps[$0].role == .work }
            let done = reps.filter { $0 <= engine.index && !engine.skipped[$0] && engine.spent[$0] > 0 }.count
            cue(audio == .guided ? SessionScript.finished(completed: done, planned: reps.count) : String(localized: "That's the session done."), urgent: true)
        }
        Task { [speaker] in
            try? await Task.sleep(for: .seconds(3))
            speaker.deactivate()
        }
    }

    private func adapt(_ trigger: AdaptationTrigger, change: AdaptationChange) {
        guard monitor.canAdapt, TrainingRules.changes(change, steps: engine.steps, after: engine.index) else { return }
        engine.replaceRemaining(with: TrainingRules.apply(change, to: engine.steps, after: engine.index))
        liveActivity.update(engine)
        monitor.didAdapt()
        saveJournal()
        adaptationTick += 1
        haptics.play(.alert)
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
            // The coach's words are written in the moment, so they can't be in the prepared
            // coach voice; with that voice on, the card and haptic carry the change instead.
            if !self.speaker.usesCoachVoice { self.speaker.say(result.value) }
            // The line stays long enough to read at a glance, then gives the screen back.
            try? await Task.sleep(for: .seconds(20))
            if self.announcement == shown { self.announcement = nil }
        }
    }

    /// Work feels different from rest: two strong taps for hard work, a soft pulse otherwise.
    private func playStepHaptic() {
        guard let step = engine.current else { return }
        haptics.play(step.role == .work && step.effort.isHard ? .workStarts : .easeStarts)
    }

    // MARK: - Picking up after Kesta was closed

    private func saveJournal(finished: Bool = false) {
        guard let startedAt else { return }
        sinceJournal = 0
        let source: SessionJournal.HeartSource = switch heartSource { case .demo: .demo; case .health: .health; case .none: .none }
        SessionJournal(
            session: session,
            engine: engine,
            monitor: monitor,
            samples: samples,
            series: series,
            adaptations: adaptations,
            stepDistances: stepDistances,
            route: route?.route.map(SessionJournal.RoutePoint.init) ?? [],
            distance: route?.distance ?? 0,
            heartSource: source,
            startedAt: startedAt,
            savedAt: .now,
            isFinished: finished
        ).save()
    }

    /// The session is kept or thrown away: nothing is left to pick up.
    func clearJournal() {
        SessionJournal.clear()
    }

    /// Restores a session from its journal. `resume` picks it up paused where it stopped;
    /// otherwise it ends where it stopped, for the debrief.
    func restore(_ journal: SessionJournal, resume: Bool) async {
        engine = journal.engine
        monitor = journal.monitor
        samples = journal.samples
        series = journal.series
        adaptations = journal.adaptations
        stepDistances = journal.stepDistances
        startedAt = journal.startedAt
        heartSource = switch journal.heartSource { case .demo: .demo; case .health: .health; case .none: .none }
        route?.restore(journal.route.map(\.location), distance: journal.distance)
        stepStartDistance = journal.distance - (stepDistances[safe: engine.index] ?? 0)
        let recovered = await health?.recoverWorkout()
        guard resume, !journal.isFinished else {
            // The workout Kesta was recording ends where the session did.
            if let recovered { startRecording(recovered: recovered) }
            quiet = true
            if !engine.isFinished { _ = engine.finish() }
            phase = .running
            finish(at: journal.savedAt)
            quiet = false
            return
        }
        if !engine.isPaused { engine.pause() }
        speaker.isEnabled = audio != .off
        if let voice { speaker.use(coachVoice: voice.files, lines: spokenLines) }
        speaker.activate()
        startRecording(recovered: recovered)
        recorder?.pause()
        route?.startRecording()
        route?.isPaused = true
        phase = .running
        liveActivity.start(session: session, engine: engine)
        stepTick += 1
        saveJournal()
        loop = Task { [weak self] in await self?.tickLoop() }
    }

    // MARK: - Spoken cues

    private func announce(step index: Int, urgent: Bool = true) {
        lastAnnounced = index
        secondsAbove = 0
        secondsBelow = 0
        lastRemaining = nil
        let line = audio == .guided ? SessionScript.stepStarts(at: index, in: engine.steps) : SessionCues.spoken(at: index, in: engine.steps)
        guard let line else { return }
        cue(line, urgent: urgent)
    }
}

/// The words for each step, spoken and shown.
enum SessionCues {
    /// Reps shorter than this get brief cues: a 30-second rep can't wait for a sentence.
    static let shortStep = 60

    /// What's said when step `index` starts. Long steps get a sentence; short reps get a word,
    /// with a sentence only for the first rep of a set and the last rep.
    static func spoken(at index: Int, in steps: [SessionStep]) -> String? {
        guard let step = steps[safe: index] else { return nil }
        let length = spokenLength(step.seconds)
        let effort = String(localized: step.effort.name).lowercased()
        let work = steps.indices.filter { steps[$0].role == .work }
        if step.endsByAthlete {
            return String(localized: "The test starts now. Even pace. Tap Done when you finish.")
        }
        switch step.role {
        case .work where step.seconds < shortStep:
            let previous = steps[safe: index - 1]
            if work.last == index { return String(localized: "Last one. Go.") }
            if previous == nil || previous?.role != .recovery || (previous?.seconds ?? 0) >= shortStep {
                return String(localized: "\(length) \(effort), then easy. Go.")
            }
            return String(localized: "Go.")
        case .recovery where step.seconds < shortStep:
            return String(localized: "Ease off.")
        case .work:
            if work.count > 1, let position = work.firstIndex(of: index) {
                return String(localized: "Rep \(position + 1) of \(work.count). \(length), \(effort).")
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

    /// Lines spoken outside any one step.
    static var fixedLines: [String] {
        [
            String(localized: "Three"), String(localized: "Two"), String(localized: "One"),
            String(localized: "Halfway."), String(localized: "Paused"), String(localized: "Resumed"),
            String(localized: "That's the session done."),
        ]
    }

    /// Every line a session may speak, so they can be prepared before it starts: each step's cue,
    /// the same cues after the rules shorten the reps, and the fixed lines.
    static func allLines(for steps: [SessionStep]) -> [String] {
        var lines = fixedLines
        let shortened = TrainingRules.apply(.shortenReps(percent: TrainingRules.shortenRepsPercent), to: steps, after: 0)
        for set in [steps, shortened] {
            for index in set.indices { if let line = spoken(at: index, in: set) { lines.append(line) } }
        }
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }

    static func number(_ value: Int) -> String {
        switch value {
        case 3: String(localized: "Three")
        case 2: String(localized: "Two")
        default: String(localized: "One")
        }
    }

    static func spokenLength(_ seconds: Int) -> String {
        if seconds >= 60, seconds % 60 == 0 {
            return seconds == 60 ? String(localized: "One minute") : String(localized: "\(seconds / 60) minutes")
        }
        if seconds > 60 {
            let minutes = seconds / 60
            return minutes == 1
                ? String(localized: "One minute \(seconds % 60) seconds")
                : String(localized: "\(minutes) minutes \(seconds % 60) seconds")
        }
        return String(localized: "\(seconds) seconds")
    }

    /// The step's name on screen: "Rep 2 of 4", "Recover", "Warm-up".
    static func title(step: SessionStep, rep: (number: Int, total: Int)?) -> LocalizedStringResource {
        if step.endsByAthlete { return "Test" }
        switch step.role {
        case .work: return rep.map { "Rep \($0.number) of \($0.total)" } ?? "Main set"
        case .recovery: return "Recover"
        case .warmUp: return step.effort > .easy ? "Pickup" : "Warm-up"
        case .coolDown: return "Cool-down"
        }
    }
}

