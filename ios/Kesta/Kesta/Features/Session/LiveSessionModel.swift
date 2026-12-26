import Accessibility
import CoachKit
import CoreLocation
import Foundation
import HealthKit
import Observation
import ProductKit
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

    /// A stretch of the session Kesta didn't see.
    struct UnseenTime: Equatable {
        /// When Kesta last ran, on the clock and on the calendar.
        var since: ContinuousClock.Instant
        var stoppedAt: Date
        /// How long it had been when Kesta came back.
        var seconds: TimeInterval
    }

    /// A change the coach just announced.
    struct Announcement: Equatable {
        var line: String
        var source: CoachSource?
        var id = UUID()
    }

    let session: PlannedSession
    /// The session itself. It moves ten times a second, so screens don't observe it: they follow
    /// `stage`, `clock` and `stepProgress`, which change only when what they show does.
    @ObservationIgnored private(set) var engine: SessionEngine {
        didSet { publish() }
    }
    /// The steps, which one, paused or done.
    private(set) var stage: SessionStage
    /// The clock in whole seconds.
    private(set) var clock: SessionClock
    /// The share of the current step done, in steps too small to see.
    private(set) var stepProgress: Double = 0
    private(set) var phase: Phase = .ready
    /// Set while handling a reply that skipped the current step by voice.
    @ObservationIgnored private var skippedByVoice = false
    private(set) var heartRate: Int?
    /// Seconds of the session with no heart-rate reading, to stop waiting for one that won't come.
    @ObservationIgnored private var secondsWithoutReading: TimeInterval = 0
    /// Whether it's still worth showing that a reading is on its way.
    private(set) var awaitsReading = true
    /// Time that passed while iOS had Kesta stopped, waiting for the athlete to say what they
    /// did in it. The session holds still until then.
    private(set) var unseen: UnseenTime?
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

    /// One thing the athlete told the coach mid-session, and the answer.
    struct CoachExchange: Identifiable, Equatable {
        var id = UUID()
        /// What the athlete said or tapped.
        var said: String
        /// What the coach said back.
        var reply: String
        var source: CoachSource
        /// The change made to the rest of the session, or nil when nothing changed.
        var change: AdaptationChange?
        /// The athlete asked to move on, and the session skipped to the next step.
        var skipped = false
    }

    /// Talking to the coach: the in-session panel follows this.
    enum CoachTalk: Equatable {
        /// The panel is closed.
        case idle
        /// The panel is open without the microphone: typing or a quick reply. `note` says why
        /// the microphone isn't listening, if it tried.
        case composing(note: ComposeNote?)
        case listening
        case thinking(said: String)
        case replied(CoachExchange)

        var isOpen: Bool { self != .idle }
    }

    enum ComposeNote: Equatable {
        /// Listening ended without any words.
        case heardNothing
        case unavailable(SpeechInput.Problem)
    }

    /// The quiet after speech that ends the athlete's turn.
    static let endOfTurn: Duration = .milliseconds(1500)
    /// The longest a turn listens for.
    static let longestTurn: Duration = .seconds(20)
    /// How long a reply stays open before the panel gives the screen back.
    static let replyHold: Duration = .seconds(9)

    private(set) var heartSource: HeartSource
    private(set) var coachTalk: CoachTalk = .idle
    /// This session's exchanges with the coach, oldest first.
    private(set) var exchanges: [CoachExchange] = []
    /// Speech to text for talking to the coach. Attached by the view from the app environment.
    @ObservationIgnored private(set) var speech: SpeechInput?
    /// Counts talking to Kai. Set by the view from the app environment.
    @ObservationIgnored var track: (AnalyticsEvent) -> Void = { _ in }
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
    @ObservationIgnored private var heart: DemoHeartRate
    @ObservationIgnored private var monitor: AdaptationMonitor
    /// Each step's heart rate, as totals.
    @ObservationIgnored private var heartByStep: [HeartRateTally]
    @ObservationIgnored private var series: [Int] = []
    @ObservationIgnored private var sinceLastSample: TimeInterval = 0
    /// While true, events update state but nothing is spoken.
    @ObservationIgnored private var quiet = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var endedAt: Date?
    /// The ID the finished session is saved under.
    @ObservationIgnored private var recordID = UUID()
    /// How long ago the last step ended, when time ran on past it.
    @ObservationIgnored private var overshoot: TimeInterval = 0
    @ObservationIgnored private let journal = SessionJournalWriter()
    @ObservationIgnored private var journalRequests = 0
    /// The step under way when a call or Siri took the audio.
    @ObservationIgnored private var interruptedAtStep: Int?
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
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var turnWatch: Task<Void, Never>?
    @ObservationIgnored private var replyVoice: Task<Void, Never>?
    @ObservationIgnored private var replyCollapse: Task<Void, Never>?
    @ObservationIgnored private var voiceRefresh: Task<Void, Never>?
    @ObservationIgnored private var voicePreparation: Task<Void, Never>?
    /// Whether cues are stopped and other audio paused for talking to the coach.
    @ObservationIgnored private var holdsAudio = false
    /// A reply is on its way or being said.
    @ObservationIgnored private var answering = false
    /// Whether this session speaks in the prepared coach voice.
    @ObservationIgnored private var usesCoachVoice = false
    /// For each engine step, its index in the planned structure. Changes that drop steps shift it.
    @ObservationIgnored private var plannedIndex: [Int]
    private let health: HealthService?
    /// The coach's prepared voice for this session's cues, when there is one.
    let voice: CueVoice?
    /// GPS for an outdoor session: distance, pace and the route.
    let route: RouteTracker?
    /// Metres covered in each step, by GPS.
    @ObservationIgnored private var stepDistances: [Double]
    @ObservationIgnored private var stepStartDistance: Double = 0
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
    @ObservationIgnored private var measured: (bpm: Int, at: ContinuousClock.Instant)?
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
        heartSource = simulatedHeartRate ? .demo : (health?.canSaveWorkouts == true ? .health : .none)
        let engine = SessionEngine(structure: session.structure)
        self.engine = engine
        stage = SessionStage(engine)
        clock = SessionClock(engine)
        let hrMax = profile.hrMax?.value ?? Formulas.tanakaHRMax(age: profile.age(on: .now))
        self.hrMax = hrMax
        hrMaxIsMeasured = profile.hrMax.map { if case .measured = $0.provenance { true } else { false } } ?? false
        heart = DemoHeartRate(hrMax: hrMax, runsHigh: heartRunsHigh)
        monitor = AdaptationMonitor(hrMax: hrMax)
        heartByStep = Array(repeating: HeartRateTally(), count: engine.steps.count)
        stepDistances = Array(repeating: 0, count: engine.steps.count)
        plannedIndex = Array(engine.steps.indices)
        route = session.mode.usesGPS ? RouteTracker() : nil
        liveActivity = SessionActivityController(speed: speed)
        speaker.audio.onInterruption = { [weak self] in self?.audioInterrupted() }
        speaker.audio.onRecovery = { [weak self] in self?.audioRecovered() }
    }

    /// Passes on what the screen shows, only when it changed.
    private func publish() {
        let stage = SessionStage(engine)
        if stage != self.stage { self.stage = stage }
        let clock = SessionClock(engine)
        if clock != self.clock { self.clock = clock }
        // A five-hundredth of the step is under a point on any iPhone.
        let progress = (engine.stepProgress * 500).rounded() / 500
        if progress != stepProgress { stepProgress = progress }
    }

    // MARK: - Controls

    /// Prepares the coach's voice for this session's cues while the athlete reads the start
    /// screen. Preparing carries on after Start, so lines that land late still play in the coach
    /// voice; until then the iPhone's voice reads them.
    func prepareVoice() async {
        guard let voice, audio != .off else { return }
        if voicePreparation == nil {
            let lines = spokenLines
            // Not tied to the start screen: leaving it for the session mustn't cancel the requests.
            voicePreparation = Task { await voice.prepare(lines) }
        }
        await voicePreparation?.value
        if phase != .ready { usesCoachVoice = speaker.usesCoachVoice }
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
        speaker.use(coachVoice: voice)
        usesCoachVoice = speaker.usesCoachVoice
        speaker.activate()
        // Held from the first count, in case the phone is locked before the first step.
        speaker.audio.staysAwake = true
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
        speaker.deactivate()
        phase = .ready
    }

    /// The session's screen is gone: nothing keeps running or holds the audio.
    func close() {
        loop?.cancel()
        route?.stop()
        speaker.deactivate()
    }

    // MARK: - Audio

    /// Plays silence between cues while nothing else is sure to keep Kesta running with the phone
    /// locked. GPS outdoors is: its background mode is made for it. An Apple Health workout isn't
    /// documented to be on iPhone, so it doesn't count.
    private func updateStaysAwake() {
        let runs = switch phase {
        case .countdown: true
        case .running: !engine.isPaused
        case .ready, .finished: false
        }
        speaker.audio.staysAwake = runs && route?.holdsAppAwake != true
    }

    /// A call, an alarm or Siri took the audio. The clock keeps going, as the athlete does.
    private func audioInterrupted() {
        interruptedAtStep = engine.index
        speaker.interrupt()
        // The microphone went with it.
        if coachTalk == .listening {
            endListening()
            compose(note: .unavailable(.audioUnavailable))
        }
    }

    /// The audio is back: say where the session is now, if it moved on meanwhile.
    private func audioRecovered() {
        defer { interruptedAtStep = nil }
        guard phase == .running, !engine.isPaused, let step = interruptedAtStep, step != engine.index else { return }
        announce(step: engine.index)
    }

    // MARK: - Apple Health

    /// Connects Apple Health from the start screen, then uses it for this session.
    func connectHealth() async {
        guard let health, heartSource == .none else { return }
        await health.requestAccess()
        updateHeartSource()
    }

    /// Checks again what Apple Health allows: on the start screen, and on coming back to it from
    /// Settings.
    func refreshHealth() async {
        guard phase == .ready, let health else { return }
        await health.refreshAccess()
        updateHeartSource()
    }

    private func updateHeartSource() {
        guard phase == .ready, heartSource != .demo else { return }
        heartSource = health?.canSaveWorkouts == true ? .health : .none
    }

    /// Starts an Apple Health workout: it supplies measured heart rate when heart-rate AirPods or a Bluetooth strap
    /// are connected, keeps the session running with the phone locked, and saves the workout.
    /// Demo heart rate is never written to Health.
    private func startRecording(recovered: HKWorkoutSession? = nil) {
        // Only real sessions at real speed are recorded: a demo never reaches Apple Health.
        guard heartSource == .health, speed == 1, let health, recorder == nil else { return }
        guard let recorder = recovered.map({ WorkoutRecorder(recovering: $0, store: health.store, mode: session.mode) })
            ?? (try? WorkoutRecorder(store: health.store, mode: session.mode))
        else {
            workoutStopped()
            return
        }
        self.recorder = recorder
        healthWorkout = .recording
        Task { [weak self] in
            do {
                // A recovered workout is already collecting.
                if recovered == nil { try await recorder.start() }
                // Picked up paused: the workout waits too.
                guard let self, self.recorder === recorder, self.phase == .running, self.engine.isPaused else { return }
                recorder.pauseIfRunning()
            } catch {
                recorder.discard()
                // Only touch state if this is still the session's recorder.
                guard let self, self.recorder === recorder else { return }
                self.recorder = nil
                self.workoutStopped()
            }
        }
        listening = Task { [weak self] in
            for await event in recorder.events {
                guard let self, self.recorder === recorder else { return }
                switch event {
                case .heartRate(let bpm): self.measured = (bpm, ContinuousClock.now)
                case .stopped: self.workoutStopped()
                }
            }
        }
    }

    /// Apple Health couldn't record, or stopped recording. The session carries on by feel, says
    /// so once, and keeps itself running with the phone locked.
    private func workoutStopped() {
        guard healthWorkout != .failed else { return }
        healthWorkout = .failed
        heartSource = .none
        measured = nil
        guard phase != .finished else { return }
        updateStaysAwake()
        show(Announcement(line: String(localized: "Apple Health isn't recording this session. It's still saved in Kesta, so go by feel."), source: nil))
    }

    /// Shows a line long enough to read at a glance, then gives the screen back.
    private func show(_ shown: Announcement) {
        announcement = shown
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if self?.announcement == shown { self?.announcement = nil }
        }
    }

    /// Saves the workout to Apple Health. Called once the athlete keeps the session.
    func saveWorkout(for record: SessionRecord) {
        guard let recorder else { return }
        self.recorder = nil
        listening?.cancel()
        healthWorkout = .saving
        let points = route?.route ?? []
        Task { [weak self, stopping] in
            await stopping?.value
            do {
                try await recorder.save(route: points, sessionID: record.id)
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
            // Resuming after unseen time picks up where Kesta stopped.
            unseen = nil
            // If a call ended without word from the system, asking to resume brings cues back.
            speaker.audio.recover()
            engine.resume()
            updateStaysAwake()
            recorder?.resume()
            route?.isPaused = false
            liveActivity.update(engine)
            saveJournal()
            speaker.say(String(localized: "Resumed"), urgent: true)
        } else {
            engine.pause()
            updateStaysAwake()
            recorder?.pause()
            route?.isPaused = true
            liveActivity.update(engine)
            saveJournal()
            speaker.say(String(localized: "Paused"), urgent: true)
        }
    }

    func skip() {
        guard phase == .running, unseen == nil else { return }
        let finishing = engine.current
        handle(engine.skip(), finishing: finishing)
    }

    func end() {
        guard phase != .finished else { return }
        loop?.cancel()
        _ = engine.finish()
        // Ending from unseen time ends where Kesta last ran.
        finish(at: unseen?.stoppedAt ?? .now)
    }

    // MARK: - Unseen time

    /// Holds the session where Kesta last ran until the athlete says what they did since.
    private func holdForUnseen(since: ContinuousClock.Instant, seconds: TimeInterval) {
        closeCoach()
        engine.pause()
        recorder?.pause()
        route?.isPaused = true
        unseen = UnseenTime(since: since, stoppedAt: .now.addingTimeInterval(-seconds), seconds: seconds)
        updateStaysAwake()
        liveActivity.update(engine)
        saveJournal()
        haptics.play(.alert)
    }

    /// The athlete kept going, so the session catches up to now on their word.
    func keptGoing() {
        guard phase == .running, let unseen else { return }
        self.unseen = nil
        engine.resume()
        recorder?.resume()
        route?.isPaused = false
        updateStaysAwake()
        catchUp(by: (ContinuousClock.now - unseen.since) / .seconds(1))
        guard phase == .running else { return }
        liveActivity.update(engine)
        saveJournal()
    }

    // MARK: - The record

    func makeRecord() -> SessionRecord {
        let planned = session.structure.steps.filter { $0.seconds > 0 || $0.measure == .open }
        let steps = engine.steps.indices.compactMap { index -> StepResult? in
            let spent = Int(engine.spent[index].rounded())
            // Steps never reached aren't part of what was done.
            guard index <= engine.index || spent > 0 else { return nil }
            let heart = heartByStep[safe: index]
            return StepResult(
                role: engine.steps[index].role,
                effort: engine.steps[index].effort,
                plannedSeconds: planned[safe: plannedIndex[safe: index] ?? index]?.seconds ?? engine.steps[index].seconds,
                actualSeconds: spent,
                skipped: engine.skipped[index],
                averageHeartRate: heart?.average,
                peakHeartRate: heart?.peak,
                distanceMeters: measuredDistance ? stepDistances[index] : nil
            )
        }
        return SessionRecord(
            id: recordID,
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
        RouteStore.save(route.route, for: record.id)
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
            // iOS stopped Kesta for a while. A step may have come and gone unseen, so the athlete
            // says whether they did it; a short gap inside a step just catches up.
            if elapsed > 2, engine.asksAboutUnseen(elapsed * speed) {
                holdForUnseen(since: now - .seconds(elapsed), seconds: elapsed)
            } else if elapsed > 2 {
                catchUp(by: elapsed)
            } else {
                tick(by: elapsed * speed)
            }
            updateStaysAwake()
            // Paused, nothing changes, so there's nothing new to save.
            guard !engine.isPaused else { continue }
            sinceJournal += elapsed
            if sinceJournal >= 10, phase == .running { saveJournal() }
        }
    }

    /// Moves on after a gap, quietly, and announces only where the athlete is now, instead of
    /// replaying every cue at once.
    private func catchUp(by elapsed: TimeInterval) {
        quiet = true
        tick(by: elapsed * speed)
        quiet = false
        if phase == .running, !engine.isPaused, lastAnnounced != engine.index { announce(step: engine.index) }
    }

    private func tick(by seconds: TimeInterval) {
        guard !engine.isPaused else { return }
        var left = seconds
        while left > 0, phase == .running, let step = engine.current {
            let chunk = min(1, left)
            left -= chunk
            let index = engine.index
            if let reading = currentReading(step: step, chunk: chunk, index: index) {
                if heartRate != reading { heartRate = reading }
                if !awaitsReading { awaitsReading = true }
                if heartByStep.indices.contains(index) { heartByStep[index].add(reading, for: chunk) }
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
                if heartRate != nil { heartRate = nil }
                monitor.readingLost()
                secondsWithoutReading += chunk
                if awaitsReading, secondsWithoutReading >= 60 { awaitsReading = false }
            }
            let before = engine.elapsed
            let events = engine.advance(by: chunk)
            if engine.isFinished {
                // Time left over after the last step, so the end is when it really ended.
                overshoot = max(0, chunk - (engine.elapsed - before) + left) / speed
            }
            handle(events, finishing: step)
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
                // A recovery that was skipped never had the chance to bring heart rate down.
                if let step, engine.skipped[safe: index - 1] != true, let trigger = monitor.recoveryEnded(step) {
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
                finish(at: .now.addingTimeInterval(-overshoot))
            }
        }
    }

    private func finish(at end: Date = .now) {
        guard phase != .finished else { return }
        loop?.cancel()
        phrasing?.cancel()
        listening?.cancel()
        closeCoach()
        talking?.cancel()
        replyVoice?.cancel()
        voiceRefresh?.cancel()
        answering = false
        giveBackAudio()
        phase = .finished
        unseen = nil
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
        // The closing line is said in full before music comes back up.
        Task { [speaker] in await speaker.deactivateWhenQuiet() }
    }

    private func adapt(_ trigger: AdaptationTrigger, change: AdaptationChange) {
        guard monitor.canAdapt, TrainingRules.changes(change, steps: engine.steps, after: engine.index) else { return }
        let repsLeft = TrainingRules.workRepsLeft(in: TrainingRules.apply(change, to: engine.steps, after: engine.index), after: engine.index)
        let context = AdaptationContext(trigger: trigger, change: change, mode: session.mode, repsLeft: repsLeft)
        // The change is recorded now with the standard line; the coach's words replace it when
        // they arrive, so ending right away still keeps the change.
        guard let recordIndex = commit(trigger, change: change, line: SessionLines.adaptation(context)) else { return }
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
            if !self.usesCoachVoice { self.speaker.say(result.value) }
            // The line stays long enough to read at a glance, then gives the screen back.
            try? await Task.sleep(for: .seconds(20))
            if self.announcement == shown { self.announcement = nil }
        }
    }

    /// Applies a change the rules allowed to the rest of the session and records it: the steps,
    /// the Live Activity, the adaptation count, the journal and a haptic. Returns the record's
    /// index, or nil if the change couldn't be applied.
    @discardableResult
    private func commit(_ trigger: AdaptationTrigger, change: AdaptationChange, line: String) -> Int? {
        let adapted = TrainingRules.apply(change, to: engine.steps, after: engine.index)
        guard let updated = engine.replacingRemaining(with: adapted) else { return nil }
        if adapted.count != engine.steps.count {
            // Steps were dropped: the per-step records follow the steps that are left.
            let kept = engine.originalIndices(of: adapted)
            heartByStep = kept.map { heartByStep[safe: $0] ?? HeartRateTally() }
            stepDistances = kept.map { stepDistances[safe: $0] ?? 0 }
            plannedIndex = kept.map { plannedIndex[safe: $0] ?? $0 }
        }
        engine = updated
        liveActivity.update(engine)
        monitor.didAdapt()
        adaptationTick += 1
        haptics.play(.alert)
        adaptations.append(AdaptationRecord(trigger: trigger, change: change, atSecond: Int(engine.elapsed), line: line))
        saveJournal()
        refreshCoachVoice()
        return adaptations.count - 1
    }

    // MARK: - Talking to the coach

    /// Attaches speech to text, once, from the app environment.
    func attach(speech: SpeechInput) {
        if self.speech == nil { self.speech = speech }
    }

    /// Opens the coach and starts listening. Cues stop and music pauses until the coach has
    /// answered. Without a microphone, the panel opens for a quick reply or typing instead.
    /// The session clock keeps running throughout.
    func openCoach() {
        guard phase == .running, unseen == nil else { return }
        // Make sure the on-device model is loaded while the athlete speaks.
        Task { [coach] in await coach.prewarm() }
        switch coachTalk {
        case .idle, .composing, .replied: listen()
        case .listening, .thinking: return
        }
    }

    /// Listens for what the athlete says. Ends the turn after a pause in speech.
    func listen() {
        guard phase == .running else { return }
        replyCollapse?.cancel()
        takeAudio()
        guard let speech else {
            compose(note: .unavailable(.unsupported))
            return
        }
        coachTalk = .listening
        Task { [weak self] in
            do {
                try await speech.start()
                guard let self else { return }
                if self.coachTalk == .listening, speech.state == .listening {
                    self.watchTurn()
                } else if self.coachTalk == .listening {
                    self.compose(note: nil)
                }
            } catch {
                guard let self, self.coachTalk == .listening else { return }
                self.compose(note: .unavailable(error as? SpeechInput.Problem ?? .audioUnavailable))
            }
        }
    }

    /// Ends listening and sends what was heard.
    func sendSpeech() {
        guard coachTalk == .listening, let speech else { return }
        turnWatch?.cancel()
        let heard = speech.transcript
        guard !heard.isEmpty else {
            endListening()
            compose(note: .heardNothing)
            return
        }
        coachTalk = .thinking(said: heard)
        Task { [weak self] in
            // Music stays paused: the coach answers first.
            let text = await speech.stop(releasingAudio: false)
            guard let self else { return }
            guard case .thinking = self.coachTalk else {
                // Closed before it was sent, so no reply is coming to give the audio back.
                if self.coachTalk == .idle, !self.answering { self.giveBackAudio() }
                return
            }
            if text.isEmpty {
                self.compose(note: .heardNothing)
            } else {
                self.tellCoach(text)
            }
        }
    }

    /// Stops listening so the athlete can type or pick a quick reply.
    func stopListening() {
        guard coachTalk == .listening else { return }
        endListening()
        compose(note: nil)
    }

    /// Opens the panel for a quick reply or typing. Nobody is speaking, so cues and music carry
    /// on underneath: a panel left open, or opened by a pocket, never silences the session.
    private func compose(note: ComposeNote?) {
        coachTalk = .composing(note: note)
        giveBackAudio()
    }

    /// Closes the panel. A reply already on its way still arrives, is said, and then the audio
    /// goes back; otherwise it goes back now.
    func closeCoach() {
        endListening()
        replyCollapse?.cancel()
        let waiting: Bool = if case .thinking = coachTalk { true } else { false }
        coachTalk = .idle
        if !waiting, !answering { giveBackAudio() }
    }

    /// Tells the coach how it's going ("I slept badly", "my knee hurts"). The coach answers
    /// aloud and on screen, and the rules change the rest of the session if they allow it.
    func tellCoach(_ text: String) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, phase == .running else { return }
        endListening()
        takeAudio()
        replyCollapse?.cancel()
        coachTalk = .thinking(said: said)
        let request = MidSessionRequest(
            text: said,
            archetype: session.archetype,
            mode: session.mode,
            steps: engine.steps,
            currentIndex: engine.index,
            canAdapt: monitor.canAdapt
        )
        talking?.cancel()
        answering = true
        let asked = ContinuousClock.now
        // Danger, pain, "skip this" and "I'm done" need no model: act now, while the athlete is
        // still moving.
        if let immediate = MidSessionResponse.immediate(for: request) {
            coachReplied(said: said, result: CoachResult(value: immediate, source: .rules, task: .midSession, promptVersion: 0, attempts: []), askedAt: request.currentIndex, waited: .zero)
            return
        }
        talking = Task { [weak self, coach] in
            let result = await coach.respondMidSession(request)
            guard let self, !Task.isCancelled, self.phase == .running else { return }
            self.coachReplied(said: said, result: result, askedAt: request.currentIndex, waited: ContinuousClock.now - asked)
        }
    }

    /// `askedAt` is the step the athlete was on when they spoke: a skip applies only if the
    /// session is still on it, so a slow reply never skips the step after.
    private func coachReplied(said: String, result: CoachResult<MidSessionResponse>, askedAt: Int, waited: Duration) {
        let response = result.value
        func count(changed: Bool) {
            track(.sessionCoached(source: result.source.measured, milliseconds: Int(waited / .milliseconds(1)), changedSession: changed))
        }
        switch response.action {
        case .endSession?:
            // Ending by voice: the session's own closing line answers, then the debrief.
            exchanges.append(CoachExchange(said: said, reply: response.line, source: result.source, change: nil))
            answering = false
            coachTalk = .idle
            count(changed: true)
            end()
            return
        case .skipStep?:
            if phase == .running, engine.index == askedAt, let current = engine.current {
                skippedByVoice = true
                moveOnQuietly(from: current)
            }
        case .pause?, nil:
            break
        }
        var applied: AdaptationChange?
        defer { skippedByVoice = false }
        // The rules allowed the change for the session as it was asked about; the session kept
        // running meanwhile, so it must still apply now. Pain and feeling unwell always apply and
        // are always recorded, past the adaptation limit and on the last step too.
        if let change = response.change, let trigger = response.trigger,
           trigger == .pain || trigger == .unwell
           || (monitor.canAdapt && TrainingRules.changes(change, steps: engine.steps, after: engine.index)),
           commit(trigger, change: change, line: response.line) != nil {
            applied = change
            if change == .coolDownNow, let current = engine.current, current.role != .coolDown,
               engine.next?.role == .coolDown {
                // Straight into the cool-down, whatever step this was.
                moveOnQuietly(from: current)
            }
        }
        let pauses = response.action == .pause
        count(changed: applied != nil || skippedByVoice || pauses)
        if pauses { pauseForSafety() }
        let exchange = CoachExchange(said: said, reply: response.line, source: result.source, change: applied, skipped: skippedByVoice)
        exchanges.append(exchange)
        if exchanges.count > 8 { exchanges.removeFirst() }

        phrasing?.cancel()
        let shown = Announcement(line: response.line, source: result.source)
        announcement = shown
        if pauses {
            // The panel closes, so the athlete sees what to do next to Resume and End.
            coachTalk = .idle
            AccessibilityNotification.Announcement(String(localized: "Coach: \(response.line)")).post()
        } else if case .thinking = coachTalk {
            coachTalk = .replied(exchange)
        }
        speakReply(response.line)

        replyCollapse = Task { [weak self] in
            try? await Task.sleep(for: Self.replyHold)
            guard let self, !Task.isCancelled else { return }
            if self.coachTalk == .replied(exchange) { self.coachTalk = .idle }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            // Advice to stop stays up for as long as the session is paused on it.
            while pauses, let self, self.announcement == shown, self.engine.isPaused {
                try? await Task.sleep(for: .seconds(1))
            }
            if self?.announcement == shown { self?.announcement = nil }
        }
    }

    /// Starts the next step without its cues: the coach's reply says it. The card shows the new
    /// step's words, since the old step's no longer apply.
    private func moveOnQuietly(from current: SessionStep) {
        quiet = true
        handle(engine.skip(), finishing: current)
        quiet = false
        lastAnnounced = engine.index
        playStepHaptic()
        transcript = audio == .guided ? SessionScript.stepStarts(at: engine.index, in: engine.steps).map { Transcript(line: $0) } : nil
    }

    /// Pauses because the athlete feels unwell or hurt. Says nothing itself: the coach's reply
    /// tells them to stop.
    private func pauseForSafety() {
        guard phase == .running, !engine.isPaused else { return }
        engine.pause()
        updateStaysAwake()
        recorder?.pause()
        route?.isPaused = true
        liveActivity.update(engine)
        saveJournal()
    }

    /// Says the coach's reply with music still paused: in the coach's own voice when the session
    /// uses it and the line arrives within a few seconds, otherwise in the iPhone's voice. Then
    /// music and cues resume.
    private func speakReply(_ line: String) {
        replyVoice?.cancel()
        replyVoice = Task { [weak self, coach] in
            guard let self else { return }
            if self.audio != .off {
                let spoken: SpokenAudio? = self.usesCoachVoice
                    ? await withTimeout(.seconds(4), fallback: nil) { await coach.speech(for: line) }
                    : nil
                guard !Task.isCancelled else { return }
                await self.speaker.sayReply(line, audio: spoken?.wav)
            }
            guard !Task.isCancelled else { return }
            self.answering = false
            // Hand back unless the athlete is already talking again.
            switch self.coachTalk {
            case .listening, .thinking: break
            default: self.giveBackAudio()
            }
        }
    }

    /// After a change, the session says lines the coach voice may not have yet. Prepares them;
    /// until each is ready, the iPhone's voice reads it.
    private func refreshCoachVoice() {
        guard usesCoachVoice, let voice else { return }
        let lines = spokenLines
        voiceRefresh?.cancel()
        voiceRefresh = Task { await voice.update(lines) }
    }

    /// Ends the turn after a pause once there are words, or after the longest turn.
    private func watchTurn() {
        turnWatch?.cancel()
        turnWatch = Task { [weak self] in
            let started = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.coachTalk == .listening, let speech = self.speech else { return }
                if let silence = speech.silence, silence >= Self.endOfTurn {
                    self.sendSpeech()
                    return
                }
                if speech.lostMicrophone, speech.transcript.isEmpty {
                    self.endListening()
                    self.compose(note: .unavailable(.audioUnavailable))
                    return
                }
                if speech.lostMicrophone || ContinuousClock.now - started >= Self.longestTurn {
                    if speech.transcript.isEmpty {
                        self.endListening()
                        self.compose(note: .heardNothing)
                    } else {
                        self.sendSpeech()
                    }
                    return
                }
            }
        }
    }

    /// Stops the microphone. Music stays paused until `giveBackAudio()`.
    private func endListening() {
        turnWatch?.cancel()
        guard let speech, coachTalk == .listening || speech.state != .idle else { return }
        speech.cancel(releasingAudio: false)
    }

    /// Stops cues and pauses other apps' audio while the athlete talks to the coach.
    private func takeAudio() {
        // Also when it's already held: a reply still being said lets cues through again, and
        // they mustn't be spoken into the microphone.
        holdsAudio = true
        speaker.takeOver()
    }

    /// Music resumes and cues carry on.
    private func giveBackAudio() {
        guard holdsAudio else { return }
        holdsAudio = false
        speaker.handBack()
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
        let journal = SessionJournal(
            session: session,
            engine: engine,
            monitor: monitor,
            heart: heartByStep,
            series: series,
            adaptations: adaptations,
            stepDistances: stepDistances,
            stepStartDistance: stepStartDistance,
            plannedIndex: plannedIndex,
            recordID: recordID,
            route: route?.route.map(SessionJournal.RoutePoint.init) ?? [],
            distance: route?.distance ?? 0,
            heartSource: source,
            startedAt: startedAt,
            savedAt: .now,
            isFinished: finished
        )
        journalRequests += 1
        Task { [writer = self.journal, request = journalRequests] in await writer.save(journal, request: request) }
    }

    /// The session is kept or thrown away: nothing is left to pick up.
    func clearJournal() {
        journalRequests += 1
        Task { [journal, request = journalRequests] in await journal.clear(request: request) }
    }

    /// Restores a session from its journal. `resume` picks it up paused where it stopped;
    /// otherwise it ends where it stopped, for the debrief.
    func restore(_ journal: SessionJournal, resume: Bool) async {
        engine = journal.engine
        monitor = journal.monitor
        heartByStep = journal.heart
        series = journal.series
        adaptations = journal.adaptations
        stepDistances = journal.stepDistances
        plannedIndex = journal.plannedIndex
        recordID = journal.recordID
        startedAt = journal.startedAt
        heartSource = switch journal.heartSource { case .demo: .demo; case .health: .health; case .none: .none }
        route?.restore(journal.route.map(\.location), distance: journal.distance)
        stepStartDistance = journal.stepStartDistance
        // At launch Kesta may not know yet what Apple Health allows.
        await health?.refreshAccess()
        let recovered = await health?.recoverWorkout()
        if heartSource == .health, health?.canSaveWorkouts != true { heartSource = .none }
        if let recovered, heartSource != .health { health?.abandon(recovered) }
        guard resume, !journal.isFinished else {
            // The workout Kesta was recording ends where the session did.
            if let recovered, heartSource == .health { startRecording(recovered: recovered) }
            quiet = true
            if !engine.isFinished { _ = engine.finish() }
            phase = .running
            finish(at: journal.savedAt)
            quiet = false
            return
        }
        if !engine.isPaused { engine.pause() }
        speaker.isEnabled = audio != .off
        speaker.use(coachVoice: voice)
        usesCoachVoice = speaker.usesCoachVoice
        speaker.activate()
        phase = .running
        // Joins the workout as paused as the session is.
        startRecording(recovered: heartSource == .health ? recovered : nil)
        route?.startRecording()
        route?.isPaused = true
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

