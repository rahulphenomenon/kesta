import Foundation

/// Whether the athlete has Kesta Pro.
public enum ProStatus: Hashable, Sendable {
    /// Not known yet: purchases aren't set up, or the store hasn't answered once.
    case unknown
    case free
    case pro
}

/// What Kesta Pro opens once the free sessions are used. Everything not listed here is free:
/// onboarding, the plan and moving it around, history, progress, settings, export and deletion.
public enum ProFeature: String, CaseIterable, Hashable, Sendable {
    case session
    case coach
    case newPlan
}

/// Decides what needs Kesta Pro.
///
/// The athlete tries everything first: the opening sessions are free, with nothing held back.
/// The policy fails open. When Kesta can't tell whether someone has paid, they train.
public struct AccessPolicy: Hashable, Sendable {
    public var status: ProStatus
    /// Off opens everything, from Remote Config, if selling ever breaks.
    public var isPaywallEnabled: Bool
    public var freeSessions: Int
    public var finishedSessions: Int

    public init(status: ProStatus, isPaywallEnabled: Bool, freeSessions: Int, finishedSessions: Int) {
        self.status = status
        self.isPaywallEnabled = isPaywallEnabled
        self.freeSessions = max(0, freeSessions)
        self.finishedSessions = max(0, finishedSessions)
    }

    /// Whether Kesta is holding anything back from this athlete, now or later.
    private var isMetered: Bool { isPaywallEnabled && status == .free }

    /// Free sessions still to use. `nil` when they aren't being counted.
    public var freeSessionsLeft: Int? {
        isMetered ? max(0, freeSessions - finishedSessions) : nil
    }

    public func allows(_ feature: ProFeature) -> Bool {
        guard isMetered else { return true }
        // A first plan always gets built; the trial is counted in finished sessions.
        return finishedSessions < freeSessions
    }

    /// Whether to show Kesta Pro anywhere at all.
    public var isOffered: Bool { isMetered }
}
