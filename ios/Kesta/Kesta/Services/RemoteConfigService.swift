import CoachKit
import FirebaseRemoteConfig
import Foundation
import Observation
import os

/// Remote Config, with defaults bundled in `RemoteConfigDefaults.plist` so the first launch
/// works offline. The keys match firebase/remoteconfig.template.json.
@MainActor
@Observable
final class RemoteConfigService {
    enum State: Equatable {
        case bundledDefaults
        case fetching
        case active(fetchedAt: Date)
        /// The fetch failed; the last activated values (or bundled defaults) stay in use.
        case fetchFailed
    }

    enum Key: String, CaseIterable {
        case cloudModel = "ai_cloud_model"
        case fastCloudModel = "ai_cloud_model_fast"
        case routing = "ai_routing"
        case adaptBudgetMilliseconds = "ai_adapt_budget_ms"
        case speechModel = "ai_speech_model"
        case speechVoice = "ai_speech_voice"
        case privacyPolicy = "privacy_policy_url"
        case terms = "terms_url"
        case support = "support_url"
        case paywallEnabled = "paywall_enabled"
        case freeSessions = "paywall_free_sessions"
        case paywallAfterOnboarding = "paywall_after_onboarding"
    }

    private(set) var state: State = .bundledDefaults
    private(set) var values: Values
    private let remoteConfig: RemoteConfig
    private let logger = Logger(subsystem: "app.kesta", category: "RemoteConfig")

    struct Values: Equatable {
        var cloudModel: String
        var fastCloudModel: String
        var routing: [CoachTask: InferenceMode]
        var adaptBudget: Duration
        var speechModel: String
        var speechVoice: String
        /// Where the privacy policy lives, so it can move without an app update.
        var privacyPolicy: URL?
        var terms: URL?
        var support: URL?
        /// Off opens everything, if selling ever breaks.
        var paywallEnabled: Bool
        /// Sessions to finish before Kesta Pro is needed.
        var freeSessions: Int
        /// Whether Kesta Pro is introduced once, when the first plan is ready.
        var paywallAfterOnboarding: Bool
    }

    init(remoteConfig: RemoteConfig = RemoteConfig.remoteConfig()) {
        self.remoteConfig = remoteConfig
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #endif
        remoteConfig.configSettings = settings
        remoteConfig.setDefaults(fromPlist: "RemoteConfigDefaults")
        values = Self.read(remoteConfig)
    }

    func fetchAndActivate() async {
        state = .fetching
        do {
            _ = try await remoteConfig.fetchAndActivate()
            values = Self.read(remoteConfig)
            state = .active(fetchedAt: remoteConfig.lastFetchTime ?? .now)
        } catch {
            state = .fetchFailed
            logger.notice("Remote Config fetch failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private static func read(_ config: RemoteConfig) -> Values {
        let budget = config[Key.adaptBudgetMilliseconds.rawValue].numberValue.intValue
        return Values(
            cloudModel: config[Key.cloudModel.rawValue].stringValue,
            fastCloudModel: config[Key.fastCloudModel.rawValue].stringValue,
            routing: CoachConfiguration.parseRouting(json: config[Key.routing.rawValue].stringValue),
            // Clamped so a bad remote value can't make in-session adaptation hang or never run.
            adaptBudget: .milliseconds(min(max(budget, 500), 5000)),
            speechModel: config[Key.speechModel.rawValue].stringValue,
            speechVoice: config[Key.speechVoice.rawValue].stringValue,
            privacyPolicy: link(config, .privacyPolicy),
            terms: link(config, .terms),
            support: link(config, .support),
            paywallEnabled: config[Key.paywallEnabled.rawValue].boolValue,
            // Clamped so a bad remote value can't give everything away or take the trial back.
            freeSessions: min(max(config[Key.freeSessions.rawValue].numberValue.intValue, 1), 30),
            paywallAfterOnboarding: config[Key.paywallAfterOnboarding.rawValue].boolValue
        )
    }

    /// A page to open: https, or a mail address for support.
    private static func link(_ config: RemoteConfig, _ key: Key) -> URL? {
        guard let url = URL(string: config[key.rawValue].stringValue), let scheme = url.scheme else { return nil }
        return scheme == "https" || (key == .support && scheme == "mailto") ? url : nil
    }
}
