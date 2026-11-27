import CoreHaptics
import os

/// What a session feels like in the hand: each moment has its own pattern, so the athlete can
/// tell work from rest without looking. Silent where the phone has no haptics.
@MainActor
final class SessionHaptics {
    enum Moment {
        /// A hard rep starts: two strong taps.
        case workStarts
        /// Recovery, warm-up or cool-down starts: one soft, fading pulse.
        case easeStarts
        /// The last three seconds of a step: a light tick each.
        case countdown
        /// Halfway through a long rep: one firm tap.
        case halfway
        /// The rules changed the rest of the session, or something needs a look.
        case alert
        /// The session is done: three rising taps.
        case finished
    }

    var isEnabled = true
    private var engine: CHHapticEngine?
    private let logger = Logger(subsystem: "app.kesta", category: "Haptics")

    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            // Haptics play only while Kesta is in front; the engine stops itself otherwise.
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak engine] in try? engine?.start() }
            self.engine = engine
        } catch {
            logger.error("Haptics unavailable: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func play(_ moment: Moment) {
        guard isEnabled, let engine else { return }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: Self.events(for: moment), parameters: []))
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            logger.error("Haptic failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private static func tap(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }

    static func events(for moment: Moment) -> [CHHapticEvent] {
        switch moment {
        case .workStarts:
            [tap(at: 0, intensity: 1, sharpness: 0.8), tap(at: 0.12, intensity: 1, sharpness: 0.8)]
        case .easeStarts:
            [CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.6),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
                CHHapticEventParameter(parameterID: .decayTime, value: 0.5),
                CHHapticEventParameter(parameterID: .sustained, value: 0),
            ], relativeTime: 0, duration: 0.6)]
        case .countdown:
            [tap(at: 0, intensity: 0.5, sharpness: 0.9)]
        case .halfway:
            [tap(at: 0, intensity: 0.8, sharpness: 0.5)]
        case .alert:
            [tap(at: 0, intensity: 0.9, sharpness: 1), tap(at: 0.1, intensity: 0.9, sharpness: 1), tap(at: 0.2, intensity: 0.9, sharpness: 1)]
        case .finished:
            [tap(at: 0, intensity: 0.5, sharpness: 0.4), tap(at: 0.15, intensity: 0.75, sharpness: 0.6), tap(at: 0.3, intensity: 1, sharpness: 0.8)]
        }
    }
}
