import Foundation
import PostHog
import ProductKit

/// Sends Kesta's events to PostHog.
///
/// Only the events in `AnalyticsEvent` are sent, plus the SDK's app opened, installed and
/// updated events. Screens, taps, session recordings and surveys are off, here and in the
/// package's traits, so nothing on screen can leak into analytics.
public struct PostHogAnalytics: AnalyticsSink {
    /// `sharing` is the athlete's choice in Settings. Off sends nothing, not even the first
    /// launch.
    public init(projectToken: String, host: String, sharing: Bool) {
        let config = PostHogConfig(projectToken: projectToken, host: host)
        config.captureScreenViews = false
        config.captureApplicationLifecycleEvents = true
        config.enableSwizzling = false
        config.sendFeatureFlagEvent = false
        config.preloadFeatureFlags = false
        config.personProfiles = .identifiedOnly
        // The country in the iPhone's settings is enough (`AnalyticsContext`); no lookup of where
        // the connection comes from.
        config.disableGeoIp = true
        config.optOut = !sharing
        PostHogSDK.shared.setup(config)
        // The SDK remembers an earlier choice; the app's own setting always wins.
        setSharing(sharing)
    }

    public func track(_ event: AnalyticsEvent) {
        PostHogSDK.shared.capture(event.name, properties: event.properties.mapValues(\.raw))
    }

    /// The account PostHog knows this iPhone by. The SDK ignores a second `identify` with another
    /// ID, which would leave a joined or replaced account's events with the one before.
    private static let accountKey = "analytics.account"

    public func identify(_ accountID: String) {
        let known = UserDefaults.standard.string(forKey: Self.accountKey)
        if let known, known != accountID { PostHogSDK.shared.reset() }
        PostHogSDK.shared.identify(accountID)
        if known != accountID { UserDefaults.standard.set(accountID, forKey: Self.accountKey) }
    }

    public func describe(_ context: AnalyticsContext) {
        PostHogSDK.shared.register(context.properties.mapValues(\.raw))
    }

    public func reset() {
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
        PostHogSDK.shared.reset()
    }

    public func setSharing(_ on: Bool) {
        if on { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
    }
}

private extension AnalyticsValue {
    var raw: Any {
        switch self {
        case .string(let value): value
        case .int(let value): value
        case .bool(let value): value
        }
    }
}
