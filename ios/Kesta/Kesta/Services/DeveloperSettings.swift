import CoachKit
import Foundation
import Observation

/// Settings → Developer. Persisted per device; never synced.
@MainActor
@Observable
final class DeveloperSettings {
    private static let routingOverrideKey = "developer.routingOverride"
    private let defaults: UserDefaults

    var routingOverride: RoutingOverride {
        didSet { defaults.set(routingOverride.rawValue, forKey: Self.routingOverrideKey) }
    }

    /// Debug builds start on-device only, so development never sends a paid cloud request by
    /// accident. Release builds route automatically.
    static var defaultRoutingOverride: RoutingOverride {
        #if DEBUG
        .forceOnDevice
        #else
        .automatic
        #endif
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        routingOverride = defaults.string(forKey: Self.routingOverrideKey).flatMap(RoutingOverride.init(rawValue:)) ?? Self.defaultRoutingOverride
    }
}
