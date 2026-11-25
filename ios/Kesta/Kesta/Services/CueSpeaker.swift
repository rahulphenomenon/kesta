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

    /// Speaks `text`, after anything already being said. An urgent cue cuts in.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled else { return }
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
