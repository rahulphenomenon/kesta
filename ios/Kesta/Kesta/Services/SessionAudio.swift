import AVFoundation
import Foundation
import os

/// A running session's hold on the iPhone's audio.
///
/// Three levels, one at a time:
/// - **steady**: Kesta plays alongside music at full volume. This is almost all of a session.
/// - **ducking**: a cue is being said, so music dips under it. The system lifts a duck only when
///   the audio session is deactivated, so going back to steady deactivates it and starts it again.
/// - **conversation**: the athlete is talking to the coach, so music pauses.
///
/// Phone calls, Siri and alarms take the audio away. `onInterruption` says when, and
/// `onRecovery` when it's back and set up again.
@MainActor
final class SessionAudio {
    private enum Level {
        case steady, ducking, conversation
    }

    /// The system took the audio away: a call, an alarm, Siri.
    var onInterruption: () -> Void = {}
    /// The audio is Kesta's again after an interruption.
    var onRecovery: () -> Void = {}
    /// The media services restarted, so every player and synthesizer has to be made again.
    var onReset: () -> Void = {}

    private(set) var isActive = false
    private(set) var isInterrupted = false
    private var level: Level = .steady
    private var silence: AVAudioPlayer?
    private var observers: [Task<Void, Never>] = []
    private let logger = Logger(subsystem: "app.kesta", category: "SessionAudio")

    /// Plays silence between cues, so the session keeps going with the phone locked.
    ///
    /// The `audio` background mode covers an app only while it plays, and a rep can pass for
    /// minutes without a cue; iOS would suspend Kesta and the next count would never come. The
    /// model asks for this only while a session is running, not paused, and GPS isn't already
    /// keeping Kesta running.
    var staysAwake = false {
        didSet { if staysAwake != oldValue { updateSilence() } }
    }

    // MARK: - Beginning and ending

    /// Takes the audio for a session, alongside whatever is playing.
    func begin() {
        guard !isActive else { return }
        isActive = true
        isInterrupted = false
        level = .steady
        observe()
        // An incoming call shown as a banner doesn't cut the cues unless it's answered.
        try? AVAudioSession.sharedInstance().setPrefersNoInterruptionsFromSystemAlerts(true)
        configure()
    }

    /// Gives the audio back for good. Other apps' audio resumes at full volume.
    func end() {
        guard isActive else { return }
        isActive = false
        isInterrupted = false
        level = .steady
        observers.forEach { $0.cancel() }
        observers = []
        updateSilence()
        deactivate()
        try? AVAudioSession.sharedInstance().setPrefersNoInterruptionsFromSystemAlerts(false)
    }

    // MARK: - Levels

    /// Music dips for a cue. During a conversation it's already paused, so nothing changes.
    func duck() {
        guard isActive, level == .steady else { return }
        level = .ducking
        configure()
    }

    /// Music pauses while the athlete talks to the coach.
    func pauseOthers() {
        guard isActive, level != .conversation else { return }
        level = .conversation
        configure()
    }

    /// Music plays on, at full volume.
    func release() {
        guard isActive, level != .steady else { return }
        level = .steady
        guard !isInterrupted else { return }
        silence?.stop()
        deactivate()
        configure()
    }

    /// Tries to take the audio back when the athlete asks for it, by resuming the session, say.
    func recover() {
        guard isActive, isInterrupted else { return }
        isInterrupted = false
        if configure() {
            onRecovery()
        } else {
            // Still taken, by a call that hasn't ended, say.
            isInterrupted = true
            updateSilence()
        }
    }

    /// Sets the audio session up for the current level. False if the system wouldn't give it.
    @discardableResult
    private func configure() -> Bool {
        guard isActive, !isInterrupted else { return false }
        defer { updateSilence() }
        do {
            let session = AVAudioSession.sharedInstance()
            switch level {
            case .steady:
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            case .ducking:
                try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            case .conversation:
                try session.setCategory(.playback, mode: .spokenAudio, options: [])
            }
            try session.setActive(true)
            return true
        } catch {
            logger.notice("Audio session unavailable: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    private func deactivate() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.notice("Couldn't hand audio back: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    // MARK: - Silence

    private func updateSilence() {
        guard isActive, staysAwake, !isInterrupted else {
            silence?.stop()
            return
        }
        if silence == nil {
            silence = try? AVAudioPlayer(data: Self.silentSecond)
            silence?.numberOfLoops = -1
        }
        if silence?.isPlaying != true, silence?.play() != true {
            logger.notice("Couldn't keep audio playing between cues")
        }
    }

    /// One second of silence as a WAV file: 8 kHz, 16-bit, mono.
    private static let silentSecond: Data = {
        let rate: UInt32 = 8_000
        let bytes = rate * 2
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        text("RIFF"); number(36 + bytes); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(rate); number(rate * 2); number(UInt16(2)); number(UInt16(16))
        text("data"); number(bytes)
        data.append(Data(count: Int(bytes)))
        return data
    }()

    // MARK: - Interruptions

    private func observe() {
        let center = NotificationCenter.default
        // Each notification is reduced to a plain value where it's read, since `Notification`
        // can't cross to the main actor.
        observers = [
            Task { [weak self] in
                for await bySystem in center.notifications(named: AVAudioSession.didBecomeInactiveNotification).map({ Self.wasTakenBySystem($0) }) where bySystem {
                    self?.interrupted()
                }
            },
            Task { [weak self] in
                // Whether or not the system suggests resuming, the interruption is over, and the
                // athlete is mid-session: the cues mix with whatever else is playing.
                for await _ in center.notifications(named: AVAudioSession.resumptionRecommendationNotification).map({ _ in true }) {
                    self?.recover()
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in true }) {
                    self?.reset()
                }
            },
        ]
    }

    /// Whether the system ended the audio session, rather than Kesta itself.
    private nonisolated static func wasTakenBySystem(_ notification: Notification) -> Bool {
        let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
        return context?.source == .system
    }

    private func interrupted() {
        guard isActive, !isInterrupted else { return }
        isInterrupted = true
        // The line under the duck is gone; coming back starts from steady.
        if level == .ducking { level = .steady }
        updateSilence()
        logger.notice("Audio interrupted")
        onInterruption()
    }

    private func reset() {
        guard isActive else { return }
        silence = nil
        isInterrupted = false
        level = .steady
        onReset()
        configure()
    }
}
