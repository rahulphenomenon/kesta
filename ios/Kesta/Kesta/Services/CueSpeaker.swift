import AVFoundation
import Foundation
import os

/// Speaks session cues over whatever is playing, ducking music only while a line is said
/// (docs/PRODUCT.md §5.4). `SessionAudio` holds the audio itself.
///
/// Every line the prepared coach voice (`CueVoice`) has is played in it, including lines that
/// finish rendering after Start; the best installed iPhone voice fills only the gaps. Lines
/// queue rather than talk over each other; an urgent cue (a count, a new step) clears the queue.
/// The coach's spoken reply is never cut: cues that fall due during it wait for it to end.
@MainActor
final class CueSpeaker: NSObject {
    private var synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var queue: [String] = []
    /// Says what's queued as the voice frees up, then lifts the duck. Runs only while there's
    /// something to say or to lift.
    private var pump: Task<Void, Never>?
    private let logger = Logger(subsystem: "app.kesta", category: "CueSpeaker")
    var isEnabled = true {
        didSet {
            guard !isEnabled else { return }
            stop()
            if !isHeld { audio.release() }
        }
    }
    let audio = SessionAudio()
    /// The coach voice, read line by line as it speaks, so lines that land late still play in it.
    private weak var coachVoice: CueVoice?
    private let voice = CueSpeaker.bestVoice()
    /// Utterances handed to the synthesizer and not yet finished. `isSpeaking` on the
    /// synthesizer turns true only once speech actually starts, which is too late to rely on.
    private var pendingUtterances: Set<ObjectIdentifier> = []
    /// When the line being said must be over, so a missed callback can't hold the queue.
    private var lineEndsBy: ContinuousClock.Instant?
    /// The coach's reply is playing: cues queue behind it instead of cutting in.
    private var replying = false

    /// How long the voice stays quiet before music comes back up. Long enough that a count,
    /// "Three, two, one", is one dip rather than three.
    private static let quietBeforeRelease: Duration = .milliseconds(1400)
    private static let pumpInterval: Duration = .milliseconds(200)

    override init() {
        super.init()
        synthesizer.delegate = self
        audio.onReset = { [weak self] in self?.rebuild() }
    }

    /// Speaks each line in the coach voice when it has that line.
    func use(coachVoice voice: CueVoice?) {
        coachVoice = voice
    }

    var usesCoachVoice: Bool { coachVoice?.hasCoachVoice ?? false }

    /// Takes the audio for the session.
    func activate() {
        audio.begin()
    }

    /// Stops at once and gives the audio back.
    func deactivate() {
        stop()
        audio.staysAwake = false
        audio.end()
    }

    /// Lets the last line finish, then gives the audio back.
    func deactivateWhenQuiet() async {
        audio.staysAwake = false
        var waited: Duration = .zero
        while isSpeaking || !queue.isEmpty, waited < .seconds(15) {
            try? await Task.sleep(for: Self.pumpInterval)
            waited += Self.pumpInterval
        }
        deactivate()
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
        guard isEnabled, !isHeld, !audio.isInterrupted, let player = try? AVAudioPlayer(data: data) else { return false }
        stop()
        return start(player)
    }

    /// The athlete is talking to the coach: cues stop and other apps' audio, such as music,
    /// pauses rather than ducks. `handBack()` resumes both.
    func takeOver() {
        isHeld = true
        audio.pauseOthers()
    }

    /// Says the coach's reply while other audio stays paused, in `audio` if it plays, otherwise
    /// in the iPhone's voice, and returns once it has been said. Cues due meanwhile wait.
    func sayReply(_ line: String, audio data: Data?) async {
        isHeld = false
        stop()
        guard isEnabled, !audio.isInterrupted else { return }
        replying = true
        defer { replying = false }
        if !(data.map { play(audio: $0) } ?? false) {
            speak(line)
        }
        // Wait for the reply to finish, polling: a missed callback mustn't hold the cues forever.
        var waited: Duration = .zero
        while isSpeaking, waited < .seconds(30) {
            try? await Task.sleep(for: Self.pumpInterval)
            waited += Self.pumpInterval
        }
    }

    /// Ends the take-over: other apps' audio resumes, and cues go back to ducking over it.
    /// Anything still being said, or queued behind it, is said first.
    func handBack() {
        isHeld = false
        if isSpeaking || !queue.isEmpty {
            startPump()
        } else {
            audio.release()
        }
    }

    /// Speaks `text`, after anything already being said. An urgent cue cuts in. Nothing is said
    /// into a phone call.
    func say(_ text: String, urgent: Bool = false) {
        guard isEnabled, !isHeld, !audio.isInterrupted else { return }
        if replying {
            // The reply plays through; the latest urgent cue replaces what was waiting.
            if urgent { queue.removeAll() }
            queue.append(text)
            startPump()
        } else if !urgent, isSpeaking || !queue.isEmpty {
            queue.append(text)
            startPump()
        } else {
            stop()
            speak(text)
        }
    }

    /// The finish callback normally moves the queue on at once; the pump covers a missed one, and
    /// brings the music back up once there's nothing more to say.
    private func startPump() {
        guard pump == nil else { return }
        pump = Task { [weak self] in
            var quiet: Duration = .zero
            while quiet < Self.quietBeforeRelease {
                try? await Task.sleep(for: Self.pumpInterval)
                // Stopped or replaced while asleep: the queue is no longer this task's to read.
                guard !Task.isCancelled, let self else { return }
                if self.replying {
                    quiet = .zero
                } else if self.isSpeaking {
                    quiet = .zero
                    if let end = self.lineEndsBy, ContinuousClock.now > end { self.stopLine() }
                } else if !self.queue.isEmpty {
                    quiet = .zero
                    self.speakNext()
                } else {
                    quiet += Self.pumpInterval
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.pump = nil
            self.audio.release()
        }
    }

    private var isSpeaking: Bool { !pendingUtterances.isEmpty || synthesizer.isSpeaking || (player?.isPlaying ?? false) }

    /// Stops talking and forgets what was waiting.
    private func stop() {
        queue.removeAll()
        pump?.cancel()
        pump = nil
        stopLine()
    }

    private func stopLine() {
        synthesizer.stopSpeaking(at: .word)
        pendingUtterances.removeAll()
        player?.stop()
        player = nil
        lineEndsBy = nil
    }

    private func speak(_ text: String) {
        if let url = coachVoice?.audio(for: text), let player = try? AVAudioPlayer(contentsOf: url), start(player) {
            return
        }
        audio.duck()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        utterance.postUtteranceDelay = 0.15
        utterance.prefersAssistiveTechnologySettings = true
        pendingUtterances.insert(ObjectIdentifier(utterance))
        // Slower than any voice reads, and more again for assistive speech settings.
        lineEndsBy = ContinuousClock.now + .seconds(6 + text.split(separator: " ").count)
        synthesizer.speak(utterance)
        startPump()
    }

    /// Plays a prepared line. False if it couldn't start.
    private func start(_ player: AVAudioPlayer) -> Bool {
        audio.duck()
        player.delegate = self
        guard player.play() else { return false }
        self.player = player
        lineEndsBy = ContinuousClock.now + .seconds(player.duration + 2)
        startPump()
        return true
    }

    private func speakNext() {
        guard !isSpeaking, !replying, !isHeld, !queue.isEmpty else { return }
        speak(queue.removeFirst())
    }

    /// The audio went away: what was being said is lost, and nothing waits to be said late.
    func interrupt() {
        stop()
    }

    /// New speech objects after the media services restarted; the old ones no longer work.
    private func rebuild() {
        stop()
        synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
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
            self.speakNext()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.pendingUtterances.remove(id) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.speakNext() }
    }
}
