import Foundation
import Observation

/// How much Kesta says during a session.
enum AudioGuidance: String, CaseIterable, Identifiable {
    /// Silent; haptics only.
    case off
    /// Each step's name and length, and the last three seconds.
    case minimal
    /// A coach in your ear: what's ahead, each rep, how to hold it, and heart-rate nudges.
    case guided

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .minimal: "Minimal"
        case .guided: "Guided"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .off: "Silent. Haptics still mark each step."
        case .minimal: "Each step and the last three seconds."
        case .guided: "What's ahead, each rep, how to hold it, and heart-rate nudges. No need to look."
        }
    }
}

/// The athlete's own settings. Kept on this iPhone.
@MainActor
@Observable
final class Preferences {
    private static let audioKey = "preferences.audio"
    private static let heartAlertsKey = "preferences.heartRateAlerts"
    private let defaults: UserDefaults

    var audio: AudioGuidance {
        didSet { defaults.set(audio.rawValue, forKey: Self.audioKey) }
    }

    /// Spoken and shown nudges when heart rate leaves the step's zone.
    var heartRateAlerts: Bool {
        didSet { defaults.set(heartRateAlerts, forKey: Self.heartAlertsKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        audio = defaults.string(forKey: Self.audioKey).flatMap(AudioGuidance.init) ?? .guided
        heartRateAlerts = defaults.object(forKey: Self.heartAlertsKey) as? Bool ?? true
    }
}
