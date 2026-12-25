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
        config.disableGeoIp = false
        config.optOut = !sharing
        PostHogSDK.shared.setup(config)
        // The SDK remembers an earlier choice; the app's own setting always wins.
        setSharing(sharing)
    }

    public func track(_ event: AnalyticsEvent) {
        PostHogSDK.shared.capture(event.name, properties: event.properties.mapValues(\.raw))
    }

    public func identify(_ accountID: String) {
        PostHogSDK.shared.identify(accountID)
    }

    public func reset() {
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
