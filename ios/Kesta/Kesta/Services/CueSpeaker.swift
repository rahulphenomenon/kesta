import AVFoundation
import os

/// Speaks session cues over whatever is playing, ducking music instead of stopping it
/// (docs/PRODUCT.md §5.4).
///
/// A session keeps one voice throughout, so it sounds like one coach: the prepared coach voice
/// (`CueVoice`) only when every line is ready, otherwise the best iPhone voice installed. Lines
/// queue rather than talk over each other; an urgent cue (a count, a new step) clears the queue.
@MainActor
final class CueSpeaker: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var queue: [String] = []
    private var draining: Task<Void, Never>?
    private let logger = Logger(subsystem: "app.kesta", category: "CueSpeaker")
    var isEnabled = true {
        didSet { if !isEnabled { stop() } }
    }
    /// The coach voice's audio by line. Used only when it covers every line of the session.
    private var prepared: [String: URL] = [:]
    private let voice = CueSpeaker.bestVoice()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Uses the coach voice for the session only if it has every line.
    func use(coachVoice files: [String: URL], lines: [String]) {
        prepared = lines.allSatisfy { files[$0] != nil } ? files : [:]
    }

    var usesCoachVoice: Bool { !prepared.isEmpty }

    func activate() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true)
        } catch {
            logger.notice("Audio session unavailable: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func deactivate() {
        stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// While true (the athlete is talking to the coach), cues are dropped rather than spoken
    /// into the microphone. The screen and haptics still carry them.
    var isHeld = false {
        didSet { if isHeld { stop() } }
    }

    /// Plays one-off audio, such as the coach's spoken reply, cutting in over anything queued.
    /// Returns false if the audio can't be played, so the caller can speak the line instead.
    @discardableResult
    func play(audio data: Data) -> Bool {
        guard isEnabled, !isHeld, let audio = try? AVAudioPlayer(data: data) else { return false }
        stop()
        audio.delegate = self
        player = audio
        return audio.play()
    }

    /// The athlete is talking to the coach: cues stop and other apps' audio, such as music,
    /// pauses rather than ducks. `handBack()` resumes both.
    func takeOver() {
        isHeld = true
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
        } catch {
            logger.notice("Couldn't pause other audio: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Says the coach's reply while other audio stays paused, in `audio` if it plays, otherwise
    /// in the iPhone's voice, and returns once it has been said.
    func sayReply(_ line: String, audio: Data?) async {
        isHeld = false
        if !(audio.map { play(audio: $0) } ?? false) {
            say(line, urgent: true)
        }
        // Wait for the reply to finish, polling: a missed callback mustn't hold the cues forever.
        var waited: Duration = .zero
        while isSpeaking, waited < .seconds(30) {
            try? await Task.sleep(for: .milliseconds(200))
            waited += .milliseconds(200)
        }
    }

    /// Ends the take-over: other apps' audio resumes, and cues go back to ducking over it.
    func handBack() {
        isHeld = false
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.notice("Couldn't hand audio back: \(String(describing: type(of: error)), privacy: .public)")
        }
        activate()
    }

    /// Speaks `text`, after anything already being said. An urgent cue cuts in.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled, !isHeld else { return }
        if urgent {
            stop()
        } else if isSpeaking {
            queue.append(text)
            drainLater()
            return
        }
        speak(text)
    }

    /// Speaks queued lines as soon as the voice is free. The finish callback normally does this;
    /// this also covers a missed callback, and never lets a line wait more than eight seconds.
    private func drainLater() {
        guard draining == nil else { return }
        draining = Task { [weak self] in
            var waited: Duration = .zero
            while let self, !self.queue.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                waited += .milliseconds(250)
                if !self.isSpeaking || waited >= .seconds(8) {
                    waited = .zero
                    self.synthesizer.stopSpeaking(at: .word)
                    self.speak(self.queue.removeFirst())
                }
            }
            self?.draining = nil
        }
    }

    private var isSpeaking: Bool { synthesizer.isSpeaking || (player?.isPlaying ?? false) }

    private func stop() {
        queue.removeAll()
        draining?.cancel()
        draining = nil
        synthesizer.stopSpeaking(at: .word)
        player?.stop()
        player = nil
    }

    private func speak(_ text: String) {
        if let url = prepared[text], let audio = try? AVAudioPlayer(contentsOf: url) {
            audio.delegate = self
            player = audio
            audio.play()
        } else {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
            utterance.postUtteranceDelay = 0.15
            utterance.prefersAssistiveTechnologySettings = true
            synthesizer.speak(utterance)
        }
    }

    private func next() {
        guard !isSpeaking, !queue.isEmpty else { return }
        speak(queue.removeFirst())
    }

    /// The most natural installed voice for the athlete's language: premium, then enhanced.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(prefix) }
        let ranked = voices.sorted { lhs, rhs in
            if lhs.quality != rhs.quality { return lhs.quality.rawValue > rhs.quality.rawValue }
            return (lhs.language == language) && (rhs.language != language)
        }
        return ranked.first(where: { $0.quality != .default }) ?? AVSpeechSynthesisVoice(language: language)
    }
}

extension CueSpeaker: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.next() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.next() }
    }
}
