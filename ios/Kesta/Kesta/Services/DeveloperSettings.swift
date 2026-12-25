import CoachKit
import Foundation
import Observation

/// Settings → Developer and Settings → Demo, in debug builds. Persisted per device; never synced.
/// A release build has neither, and ignores anything a debug build saved.
@MainActor
@Observable
final class DeveloperSettings {
    private static let routingOverrideKey = "developer.routingOverride"
    private static let sessionSpeedKey = "developer.sessionSpeed"
    private static let heartRunsHighKey = "developer.demoHeartRunsHigh"
    private static let simulatedHeartKey = "developer.simulatedHeartRate"
    private let defaults: UserDefaults

    var routingOverride: RoutingOverride {
        didSet { defaults.set(routingOverride.rawValue, forKey: Self.routingOverrideKey) }
    }

    /// How fast session time runs, for reviewing a whole session in a few minutes. Debug only.
    var sessionSpeed: Double {
        didSet { defaults.set(sessionSpeed, forKey: Self.sessionSpeedKey) }
    }

    /// Uses Kesta's simulated heart rate instead of Apple Health, for demos in the Simulator.
    /// Always labelled demo, and never saved to Health. On by default in debug builds. Always off
    /// in release, whatever an earlier build saved: nobody trains by a made-up heart rate.
    var simulatedHeartRate: Bool {
        didSet { defaults.set(simulatedHeartRate, forKey: Self.simulatedHeartKey) }
    }

    /// Makes the demo heart rate run above the zone from the second rep, so the rules adapt the
    /// session. On by default in debug builds, for demos; changes made for a simulated heart rate
    /// never change the plan (`SessionRecord.cutShort`).
    var demoHeartRunsHigh: Bool {
        didSet { defaults.set(demoHeartRunsHigh, forKey: Self.heartRunsHighKey) }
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

    /// Back to how a new install starts. Used when the athlete deletes their data.
    func reset() {
        let keys = [Self.routingOverrideKey, Self.sessionSpeedKey, Self.heartRunsHighKey, Self.simulatedHeartKey]
        for key in keys { defaults.removeObject(forKey: key) }
        let fresh = DeveloperSettings(defaults: defaults)
        routingOverride = fresh.routingOverride
        sessionSpeed = fresh.sessionSpeed
        demoHeartRunsHigh = fresh.demoHeartRunsHigh
        simulatedHeartRate = fresh.simulatedHeartRate
        // Setting them saved them again; a new install has nothing saved.
        for key in keys { defaults.removeObject(forKey: key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        sessionSpeed = max(1, defaults.double(forKey: Self.sessionSpeedKey))
        demoHeartRunsHigh = defaults.object(forKey: Self.heartRunsHighKey) as? Bool ?? true
        simulatedHeartRate = defaults.object(forKey: Self.simulatedHeartKey) as? Bool ?? true
        #else
        sessionSpeed = 1
        demoHeartRunsHigh = false
        simulatedHeartRate = false
        #endif
        #if DEBUG
        routingOverride = defaults.string(forKey: Self.routingOverrideKey).flatMap(RoutingOverride.init(rawValue:)) ?? Self.defaultRoutingOverride
        #else
        routingOverride = Self.defaultRoutingOverride
        #endif
    }
}
