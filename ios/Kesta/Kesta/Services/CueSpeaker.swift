import AVFoundation
import os

/// Speaks session cues over whatever is playing, ducking music instead of stopping it
/// (docs/PRODUCT.md §5.4).
///
/// Every line the prepared coach voice (`CueVoice`) has is played in it, including lines that
/// finish rendering after Start; the best installed iPhone voice fills only the gaps. Lines
/// queue rather than talk over each other; an urgent cue (a count, a new step) clears the queue.
/// The coach's spoken reply is never cut: cues that fall due during it wait for it to end.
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
    /// The coach voice, read line by line as it speaks, so lines that land late still play in it.
    private weak var coachVoice: CueVoice?
    private let voice = CueSpeaker.bestVoice()
    /// Utterances handed to the synthesizer and not yet finished. `isSpeaking` on the
    /// synthesizer turns true only once speech actually starts, which is too late to rely on.
    private var pendingUtterances: Set<ObjectIdentifier> = []
    /// The coach's reply is playing: cues queue behind it instead of cutting in.
    private var replying = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks each line in the coach voice when it has that line.
    func use(coachVoice voice: CueVoice?) {
        coachVoice = voice
    }

    var usesCoachVoice: Bool { coachVoice?.hasCoachVoice ?? false }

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
    /// in the iPhone's voice, and returns once it has been said. Cues due meanwhile wait.
    func sayReply(_ line: String, audio: Data?) async {
        isHeld = false
        stop()
        replying = true
        defer { replying = false }
        if !(audio.map { play(audio: $0) } ?? false) {
            speak(line)
        }
        // Wait for the reply to finish, polling: a missed callback mustn't hold the cues forever.
        var waited: Duration = .zero
        while isSpeaking, waited < .seconds(30) {
            try? await Task.sleep(for: .milliseconds(200))
            waited += .milliseconds(200)
        }
    }

    /// Ends the take-over: other apps' audio resumes, and cues go back to ducking over it.
    /// Anything still speaking is let finish first: deactivating the session under it would
    /// pause it until the session came back.
    func handBack() {
        isHeld = false
        guard !isSpeaking else {
            Task { [weak self] in
                var waited: Duration = .zero
                while let self, self.isSpeaking, !self.isHeld, waited < .seconds(15) {
                    try? await Task.sleep(for: .milliseconds(200))
                    waited += .milliseconds(200)
                }
                guard let self, !self.isHeld else { return }
                self.handBack()
            }
            return
        }
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.notice("Couldn't hand audio back: \(String(describing: type(of: error)), privacy: .public)")
        }
        activate()
        next()
    }

    /// Speaks `text`, after anything already being said. An urgent cue cuts in.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled, !isHeld else { return }
        if replying {
            // The reply plays through; the latest urgent cue replaces what was waiting.
            if urgent { queue.removeAll() }
            queue.append(text)
            drainLater()
            return
        }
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
                // The reply is never cut, and the take-over hands the queue on when it ends.
                if self.replying || self.isHeld { waited = .zero; continue }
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

    private var isSpeaking: Bool { !pendingUtterances.isEmpty || synthesizer.isSpeaking || (player?.isPlaying ?? false) }

    private func stop() {
        queue.removeAll()
        draining?.cancel()
        draining = nil
        synthesizer.stopSpeaking(at: .word)
        pendingUtterances.removeAll()
        player?.stop()
        player = nil
    }

    private func speak(_ text: String) {
        if let url = coachVoice?.audio(for: text), let audio = try? AVAudioPlayer(contentsOf: url) {
            audio.delegate = self
            player = audio
            audio.play()
        } else {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
            utterance.postUtteranceDelay = 0.15
            utterance.prefersAssistiveTechnologySettings = true
            pendingUtterances.insert(ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        }
    }

    private func next() {
        guard !isSpeaking, !replying, !isHeld, !queue.isEmpty else { return }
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
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            self.pendingUtterances.remove(id)
            self.next()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.pendingUtterances.remove(id) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.next() }
    }
}
