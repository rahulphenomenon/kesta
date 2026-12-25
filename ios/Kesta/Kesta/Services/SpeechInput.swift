import AVFoundation
import Observation
import Speech
import os

/// Push-to-talk speech to text, on this iPhone. Works offline once the language's speech model is
/// installed (Apple's `SpeechAnalyzer` with a `SpeechTranscriber`).
///
/// Call `start()`, show `transcript` and `level` while `state == .listening`, then `stop()` for
/// the final words or `cancel()` to throw them away. While listening, the audio session records
/// (Bluetooth headsets such as AirPods included) and other apps' audio, such as music, pauses.
/// Afterwards the session goes back to how it was and, unless the caller keeps the audio to
/// answer first (`releasingAudio: false`), other apps' audio resumes.
@MainActor
@Observable
final class SpeechInput {
    enum State: Equatable {
        case idle
        /// Asking for the microphone, installing the speech model or starting the audio.
        case preparing
        case listening
    }

    /// Why listening couldn't start.
    enum Problem: Error, Equatable {
        /// The athlete said no to the microphone, or it's off in Settings.
        case microphoneDenied
        /// Speech to text isn't available on this device or in this language.
        case unsupported
        /// The language's speech model isn't installed and couldn't be downloaded (offline, say).
        case modelUnavailable
        /// The microphone couldn't start: another app holds it, or there is no input.
        case audioUnavailable
    }

    private(set) var state: State = .idle
    /// The words settled so far.
    private(set) var finalized = ""
    /// The words still being recognised, which may change.
    private(set) var volatile = ""
    /// Input loudness from 0 to 1, for a waveform. Updated about twenty times a second.
    private(set) var level: Double = 0
    /// When the words last changed, to end a turn after a pause.
    private(set) var lastHeard: ContinuousClock.Instant?

    /// The microphone stopped and couldn't start again, after AirPods left mid-turn, say. What was
    /// heard before that still stands.
    private(set) var lostMicrophone = false

    /// Everything heard so far, settled and still being recognised.
    var transcript: String {
        (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Seconds since the words last changed, or nil before any words.
    var silence: Duration? {
        guard let lastHeard, !transcript.isEmpty else { return nil }
        return ContinuousClock.now - lastHeard
    }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var input: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var results: Task<Void, Never>?
    @ObservationIgnored private var routeChanges: Task<Void, Never>?
    @ObservationIgnored private var previousAudio: (category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions)?
    /// Bumped on every start, so a stale start can't overwrite a newer one.
    @ObservationIgnored private var generation = 0
    private let logger = Logger(subsystem: "app.kesta", category: "SpeechInput")

    /// Starts listening. Asks for the microphone the first time, and installs the speech model
    /// for the athlete's language if it isn't yet.
    func start() async throws(Problem) {
        guard state == .idle else { return }
        generation += 1
        let current = generation
        finalized = ""
        volatile = ""
        level = 0
        lastHeard = nil
        lostMicrophone = false
        state = .preparing
        do {
            try await begin(generation: current)
            guard generation == current else { return }
            state = .listening
        } catch {
            if generation == current { tearDown() }
            throw error
        }
    }

    /// A speech module ready to analyze, with the task following its results.
    private struct Ready {
        let analyzer: SpeechAnalyzer
        let converter: AnalyzerInputConverter
        let input: AsyncStream<AnalyzerInput>.Continuation
        let results: Task<Void, Never>
    }

    private func begin(generation current: Int) async throws(Problem) {
        guard await AVAudioApplication.requestRecordPermission() else { throw .microphoneDenied }
        // The newer transcriber where the device has it; dictation if that can't start.
        var lastProblem = Problem.unsupported
        var ready: Ready?
        for candidate in 0..<2 where ready == nil {
            guard generation == current else { return }
            do {
                ready = try await prepare(candidate == 0 ? .transcriber : .dictation)
            } catch {
                // Keep the most specific reason, such as a model that couldn't download.
                if error != .unsupported { lastProblem = error }
            }
        }
        guard let ready else { throw lastProblem }
        let (analyzer, converter, continuation) = (ready.analyzer, ready.converter, ready.input)
        guard generation == current else {
            ready.results.cancel()
            continuation.finish()
            await analyzer.cancelAndFinishNow()
            return
        }
        self.analyzer = analyzer
        results = ready.results
        input = continuation

        do {
            try useRecordingAudio()
            let engine = AVAudioEngine()
            let feeder = AudioFeeder(converter: converter, input: continuation) { [weak self] level in
                Task { @MainActor in self?.level = level }
            }
            try Self.tap(engine.inputNode, feeder: feeder)
            engine.prepare()
            try engine.start()
            self.engine = engine
            followRoute(feeder: feeder)
        } catch {
            logger.notice("Microphone didn't start: \(String(describing: type(of: error)), privacy: .public)")
            throw .audioUnavailable
        }
    }

    private enum Kind { case transcriber, dictation }

    /// Sets up one kind of speech module: its model installed, an analyzer started on an input
    /// stream, and a converter from the microphone's format.
    private func prepare(_ kind: Kind) async throws(Problem) -> Ready {
        let module: any SpeechModule
        let results: Task<Void, Never>
        switch kind {
        case .transcriber:
            guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else { throw .unsupported }
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            module = transcriber
            results = listen(to: transcriber.results) { (String($0.text.characters), $0.isFinal) }
        case .dictation:
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else { throw .unsupported }
            let dictation = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
            module = dictation
            results = listen(to: dictation.results) { (String($0.text.characters), $0.isFinal) }
        }
        do {
            try await install(module)
        } catch {
            results.cancel()
            throw error
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        var step = "converter"
        do {
            let converter = try await AnalyzerInputConverter.converter(compatibleWith: [module])
            step = "prepare"
            try await analyzer.prepareToAnalyze(in: await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]))
            step = "start"
            try await analyzer.start(inputSequence: stream)
            return Ready(analyzer: analyzer, converter: converter, input: continuation, results: results)
        } catch {
            results.cancel()
            continuation.finish()
            let error = error as NSError
            logger.notice("Speech \(String(describing: kind), privacy: .public) didn't start at \(step, privacy: .public): \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .unsupported
        }
    }

    /// Finishes listening and returns everything heard. Waits briefly for the last words.
    /// - Parameter releasingAudio: false to keep other apps' audio paused, say to speak a reply
    ///   first; the caller then deactivates the audio session itself.
    func stop(releasingAudio: Bool = true) async -> String {
        guard state != .idle else { return transcript }
        stopAudio()
        input?.finish()
        input = nil
        let analyzer = self.analyzer
        let results = self.results
        self.analyzer = nil
        state = .idle
        _ = await withTimeout(.seconds(2), fallback: ()) {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await results?.value
        }
        self.results?.cancel()
        self.results = nil
        restoreAudio(releasing: releasingAudio)
        level = 0
        return transcript
    }

    /// Stops listening and throws the words away. `releasingAudio` is as for `stop`.
    func cancel(releasingAudio: Bool = true) {
        generation += 1
        tearDown(releasingAudio: releasingAudio)
        finalized = ""
        volatile = ""
        lastHeard = nil
    }

    private func tearDown(releasingAudio: Bool = true) {
        stopAudio()
        input?.finish()
        input = nil
        if let analyzer {
            Task { await analyzer.cancelAndFinishNow() }
        }
        analyzer = nil
        results?.cancel()
        results = nil
        restoreAudio(releasing: releasingAudio)
        level = 0
        state = .idle
    }

    // MARK: - Speech

    /// Makes sure the speech model for the module's language is on this iPhone.
    private func install(_ module: any SpeechModule) async throws(Problem) {
        switch await AssetInventory.status(forModules: [module]) {
        case .installed:
            return
        case .unsupported:
            throw .unsupported
        case .supported, .downloading:
            do {
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try await request.downloadAndInstall()
                }
            } catch {
                logger.notice("Speech model install failed: \(String(describing: type(of: error)), privacy: .public)")
                throw .modelUnavailable
            }
        @unknown default:
            throw .unsupported
        }
    }

    /// Follows a module's results; `read` gives each result's text and whether it's final.
    private func listen<Results: AsyncSequence & Sendable>(to sequence: Results, read: @escaping @Sendable (Results.Element) -> (String, Bool)) -> Task<Void, Never> {
        Task { [weak self] in
            do {
                for try await result in sequence {
                    let (text, isFinal) = read(result)
                    self?.receive(text, isFinal: isFinal)
                }
            } catch {
                self?.logger.notice("Transcription ended: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
    }

    private func receive(_ text: String, isFinal: Bool) {
        if isFinal {
            finalized += text
            volatile = ""
        } else {
            volatile = text
        }
        lastHeard = .now
    }

    // MARK: - Audio

    /// Records through the built-in mic or a Bluetooth headset, and plays out loud rather than
    /// through the earpiece. Not mixable, so other apps' audio pauses while the athlete talks.
    /// Remembers the session's setup to put it back afterwards.
    private func useRecordingAudio() throws {
        let session = AVAudioSession.sharedInstance()
        previousAudio = (session.category, session.mode, session.categoryOptions)
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .defaultToSpeaker])
        try session.setActive(true)
    }

    private func restoreAudio(releasing: Bool) {
        guard let previous = previousAudio else { return }
        previousAudio = nil
        do {
            let session = AVAudioSession.sharedInstance()
            if releasing { try session.setActive(false, options: .notifyOthersOnDeactivation) }
            try session.setCategory(previous.category, mode: previous.mode, options: previous.options)
        } catch {
            logger.notice("Couldn't restore the audio session: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// The audio engine stops itself when the microphone changes, such as AirPods connecting or
    /// leaving mid-turn. Starts it again on the new one.
    private func followRoute(feeder: AudioFeeder) {
        routeChanges?.cancel()
        routeChanges = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange).map({ _ in true }) {
                guard let self, let engine = self.engine else { return }
                guard !engine.isRunning else { continue }
                do {
                    engine.inputNode.removeTap(onBus: 0)
                    try Self.tap(engine.inputNode, feeder: feeder)
                    engine.prepare()
                    try engine.start()
                } catch {
                    self.logger.notice("Microphone lost: \(String(describing: type(of: error)), privacy: .public)")
                    self.stopAudio()
                    self.lostMicrophone = true
                    return
                }
            }
        }
    }

    private func stopAudio() {
        routeChanges?.cancel()
        routeChanges = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// Installs the microphone tap. Nonisolated so the tap's closure doesn't inherit the main
    /// actor: Core Audio calls it on its own realtime thread.
    nonisolated private static func tap(_ node: AVAudioInputNode, feeder: AudioFeeder) throws {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem.audioUnavailable }
        try node.installAudioTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            feeder.receive(buffer)
        }
    }
}

/// Converts microphone buffers to the analyzer's format and measures their loudness.
///
/// `@unchecked Sendable`: Core Audio calls `receive` serially on its tap thread, and nothing else
/// touches the converter, so it's never used from two threads at once.
nonisolated private final class AudioFeeder: @unchecked Sendable {
    private let converter: AnalyzerInputConverter
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @Sendable (Double) -> Void

    init(converter: AnalyzerInputConverter, input: AsyncStream<AnalyzerInput>.Continuation, onLevel: @escaping @Sendable (Double) -> Void) {
        self.converter = converter
        self.input = input
        self.onLevel = onLevel
    }

    func receive(_ buffer: AVReadOnlyAudioPCMBuffer) {
        onLevel(Self.level(of: buffer))
        do {
            for converted in try converter.convert(AVAudioPCMBuffer(copying: buffer), at: nil) {
                input.yield(converted)
            }
        } catch {
            // A buffer that won't convert is dropped; the next one carries on.
        }
    }

    /// Loudness from 0 (quiet, below -50 dB) to 1 (full scale).
    private static func level(of buffer: AVReadOnlyAudioPCMBuffer) -> Double {
        guard buffer.frameLength > 0, case .float(let samples) = buffer.channelData(0) else { return 0 }
        var sum: Float = 0
        for index in samples.indices {
            sum += samples[index] * samples[index]
        }
        let rms = (sum / Float(samples.count)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return Double(min(max((decibels + 50) / 50, 0), 1))
    }
}

/// Runs `operation`, giving up after `timeout` with `fallback`. The operation keeps running in
/// the background if it overruns; its result is then ignored.
@MainActor
func withTimeout<T: Sendable>(_ timeout: Duration, fallback: T, operation: @escaping @Sendable () async -> T) async -> T {
    await withCheckedContinuation { continuation in
        let once = ResumeOnce(continuation)
        Task { once.resume(await operation()) }
        Task {
            try? await Task.sleep(for: timeout)
            once.resume(fallback)
        }
    }
}

/// Resumes a continuation with whichever value arrives first.
@MainActor
private final class ResumeOnce<T: Sendable> {
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
