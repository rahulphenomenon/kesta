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
    private static let cloudCoachingKey = "preferences.cloudCoaching"
    private static let sharesUsageKey = "preferences.sharesUsage"
    private static let remindsKey = "preferences.remindsOnTrainingDays"
    private static let reminderMinutesKey = "preferences.reminderMinutes"
    private static let answeredReminderKey = "preferences.answeredReminderOffer"
    private static let dismissedAccountKey = "preferences.dismissedAccountOffer"
    private let defaults: UserDefaults

    var audio: AudioGuidance {
        didSet { defaults.set(audio.rawValue, forKey: Self.audioKey) }
    }

    /// Spoken and shown nudges when heart rate leaves the step's zone.
    var heartRateAlerts: Bool {
        didSet { defaults.set(heartRateAlerts, forKey: Self.heartAlertsKey) }
    }

    /// Whether coaching may use the cloud: answers, plan and session summaries go to Google's
    /// Gemini through Firebase AI Logic, with the on-device model as the fallback. `nil` until the
    /// athlete has been asked, and only `true` lets anything leave the iPhone.
    var cloudCoaching: Bool? {
        didSet { defaults.set(cloudCoaching, forKey: Self.cloudCoachingKey) }
    }

    /// Whether to share how Kesta is used, and crash reports. `nil` until the athlete chooses,
    /// when `AnalyticsConsent` decides from where they are.
    var sharesUsage: Bool? {
        didSet { defaults.set(sharesUsage, forKey: Self.sharesUsageKey) }
    }

    /// A reminder on training days, at `reminderMinutes` past midnight.
    var remindsOnTrainingDays: Bool {
        didSet { defaults.set(remindsOnTrainingDays, forKey: Self.remindsKey) }
    }

    var reminderMinutes: Int {
        didSet { defaults.set(reminderMinutes, forKey: Self.reminderMinutesKey) }
    }

    /// The offer to turn reminders on was answered, either way.
    var answeredReminderOffer: Bool {
        didSet { defaults.set(answeredReminderOffer, forKey: Self.answeredReminderKey) }
    }

    /// The offer to keep progress with Sign in with Apple was put away.
    var dismissedAccountOffer: Bool {
        didSet { defaults.set(dismissedAccountOffer, forKey: Self.dismissedAccountKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        audio = defaults.string(forKey: Self.audioKey).flatMap(AudioGuidance.init) ?? .guided
        heartRateAlerts = defaults.object(forKey: Self.heartAlertsKey) as? Bool ?? true
        cloudCoaching = defaults.object(forKey: Self.cloudCoachingKey) as? Bool
        sharesUsage = defaults.object(forKey: Self.sharesUsageKey) as? Bool
        remindsOnTrainingDays = defaults.bool(forKey: Self.remindsKey)
        reminderMinutes = defaults.object(forKey: Self.reminderMinutesKey) as? Int ?? 7 * 60
        answeredReminderOffer = defaults.bool(forKey: Self.answeredReminderKey)
        dismissedAccountOffer = defaults.bool(forKey: Self.dismissedAccountKey)
    }

    /// Records a choice not to share usage before anything reads the settings.
    static func keepUsagePrivate(in defaults: UserDefaults) {
        guard defaults.object(forKey: sharesUsageKey) == nil else { return }
        defaults.set(false, forKey: sharesUsageKey)
    }

    /// Back to how a new install starts, when all data is deleted.
    func reset() {
        audio = .guided
        heartRateAlerts = true
        cloudCoaching = nil
        sharesUsage = nil
        remindsOnTrainingDays = false
        reminderMinutes = 7 * 60
        answeredReminderOffer = false
        dismissedAccountOffer = false
    }
}
