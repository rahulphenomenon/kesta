import AVFoundation
import os

/// Speaks session cues over whatever is playing, ducking music instead of stopping it
/// (docs/PRODUCT.md §5.4). A line with prepared coach audio (`CueVoice`) plays that; any other
/// line uses the iPhone's voice.
@MainActor
final class CueSpeaker {
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private let logger = Logger(subsystem: "app.kesta", category: "CueSpeaker")
    var isEnabled = true
    /// Prepared coach audio by line.
    var prepared: [String: URL] = [:]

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
        player?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Speaks `text`. An urgent cue (a countdown, a new rep) cuts off whatever is being said.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled else { return }
        let busy = synthesizer.isSpeaking || (player?.isPlaying ?? false)
        if busy {
            guard urgent else {
                // A non-urgent line waits its turn on the iPhone voice rather than talking over.
                speakLocally(text)
                return
            }
            synthesizer.stopSpeaking(at: .word)
            player?.stop()
        }
        if let url = prepared[text], let audio = try? AVAudioPlayer(contentsOf: url) {
            player = audio
            let started = audio.play()
            logger.info("Cue spoken by the coach voice: \(started, privacy: .public)")
        } else {
            speakLocally(text)
        }
    }

    private func speakLocally(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        utterance.prefersAssistiveTechnologySettings = true
        synthesizer.speak(utterance)
    }
}
