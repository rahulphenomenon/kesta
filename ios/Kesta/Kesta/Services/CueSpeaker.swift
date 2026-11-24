import AVFoundation
import os

/// Speaks session cues over whatever is playing, ducking music instead of stopping it
/// (docs/PRODUCT.md §5.4).
@MainActor
final class CueSpeaker {
    private let synthesizer = AVSpeechSynthesizer()
    private let logger = Logger(subsystem: "app.kesta", category: "CueSpeaker")
    var isEnabled = true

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
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Speaks `text`. An urgent cue (a countdown, a new rep) cuts off whatever is being said.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled else { return }
        if urgent, synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .word) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        utterance.prefersAssistiveTechnologySettings = true
        synthesizer.speak(utterance)
    }
}
