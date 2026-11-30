import Foundation

/// The coach's tasks. See docs/ARCHITECTURE.md §4.1 for inputs, outputs and fallbacks.
public enum CoachTask: String, CaseIterable, Hashable, Sendable, Codable {
    /// A one-line greeting that proves the AI path end to end. Used by the system check.
    case connectionCheck
    case outlineBlock
    case detailWeek
    case prepareSessionPlaybook
    case adaptInSession
    case debrief
    case interpretEdit
    case explainProgress
    /// The athlete speaks to the coach mid-workout.
    case midSession
    /// The athlete asks the coach a question about their training.
    case answerQuestion
    /// A turn in the Coach tab: Gemini as an agent with tools.
    case coachChat

    /// The default routing policy (docs/ARCHITECTURE.md §4.1). Remote Config can override it.
    public var defaultMode: InferenceMode {
        switch self {
        // Mid-workout, Gemini reads messy spoken words best when there's signal; with none, the
        // on-device model answers at once, so the coach still works on a trail or in a basement gym.
        case .outlineBlock, .explainProgress, .midSession, .coachChat:
            .preferCloud
        case .connectionCheck, .detailWeek, .prepareSessionPlaybook, .debrief, .interpretEdit, .answerQuestion:
            .preferOnDevice
        case .adaptInSession:
            .onDeviceOnly
        }
    }

    /// Planning tasks use the main cloud model; latency-sensitive tasks use the fast one when
    /// they fall back to the cloud.
    var usesFastCloudModel: Bool {
        switch self {
        case .outlineBlock, .explainProgress, .coachChat: false
        default: true
        }
    }
}

/// How a task may use the two models.
public enum InferenceMode: String, Hashable, Sendable, Codable, CaseIterable {
    case preferOnDevice
    case preferCloud
    case onDeviceOnly
    case cloudOnly
}

/// The developer switch in Settings → Developer, for demos and debugging.
public enum RoutingOverride: String, Hashable, Sendable, Codable, CaseIterable {
    case automatic
    case forceOnDevice
    case forceCloud
}

/// Routing and model settings. Built from Remote Config, with bundled defaults for offline launch.
public struct CoachConfiguration: Hashable, Sendable {
    public var cloudModel: String
    public var fastCloudModel: String
    /// Per-task mode overrides from Remote Config. Tasks not listed use `CoachTask.defaultMode`.
    public var routing: [CoachTask: InferenceMode]
    public var routingOverride: RoutingOverride
    /// The on-device latency budget for `adaptInSession`.
    public var adaptBudget: Duration
    /// The Gemini text-to-speech model for spoken cues. Empty turns the cloud voice off.
    public var speechModel: String
    /// The prebuilt Gemini voice for spoken cues.
    public var speechVoice: String

    public init(
        cloudModel: String,
        fastCloudModel: String,
        routing: [CoachTask: InferenceMode] = [:],
        routingOverride: RoutingOverride = .automatic,
        adaptBudget: Duration = .milliseconds(4000),
        speechModel: String = "",
        speechVoice: String = "Kore"
    ) {
        self.cloudModel = cloudModel
        self.fastCloudModel = fastCloudModel
        self.routing = routing
        self.routingOverride = routingOverride
        self.adaptBudget = adaptBudget
        self.speechModel = speechModel
        self.speechVoice = speechVoice
    }

    public func mode(for task: CoachTask) -> InferenceMode {
        switch routingOverride {
        case .automatic: routing[task] ?? task.defaultMode
        case .forceOnDevice: .onDeviceOnly
        case .forceCloud: .cloudOnly
        }
    }

    public func cloudModel(for task: CoachTask) -> String {
        task.usesFastCloudModel ? fastCloudModel : cloudModel
    }

    /// Parses the `ai_routing` Remote Config value: a JSON object of task name to mode name.
    /// Unknown tasks or modes are ignored, so a bad remote value can't break routing.
    public static func parseRouting(json: String) -> [CoachTask: InferenceMode] {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        var routing: [CoachTask: InferenceMode] = [:]
        for (taskName, modeName) in raw {
            if let task = CoachTask(rawValue: taskName), let mode = InferenceMode(rawValue: modeName) {
                routing[task] = mode
            }
        }
        return routing
    }
}

/// What the router knows about the device right now.
public struct RoutingConditions: Hashable, Sendable {
    public enum OnDeviceStatus: Hashable, Sendable {
        case available
        case unavailable(OnDeviceUnavailability)
    }

    public var onDevice: OnDeviceStatus
    /// The prompt's measured size on the on-device model, plus response headroom, or `nil` when
    /// it wasn't measured (for example because the model is unavailable).
    public var onDeviceTokenEstimate: Int?
    /// The on-device context window. Zero or less means the system didn't report one (as in the
    /// Simulator); the router then doesn't pre-filter by size and relies on the model's own
    /// context error to fall back.
    public var onDeviceContextSize: Int
    public var isForeground: Bool
    public var isOnline: Bool

    public init(
        onDevice: OnDeviceStatus,
        onDeviceTokenEstimate: Int?,
        onDeviceContextSize: Int,
        isForeground: Bool,
        isOnline: Bool
    ) {
        self.onDevice = onDevice
        self.onDeviceTokenEstimate = onDeviceTokenEstimate
        self.onDeviceContextSize = onDeviceContextSize
        self.isForeground = isForeground
        self.isOnline = isOnline
    }
}

/// The two kinds of model a request can go to, without the cloud model's name.
public enum RouteKind: Hashable, Sendable, CaseIterable {
    case onDevice
    case cloud
}

extension InferenceMode {
    /// The order in which the router tries models for this mode. Rules always come after.
    public var routeOrder: [RouteKind] {
        switch self {
        case .preferOnDevice: [.onDevice, .cloud]
        case .preferCloud: [.cloud, .onDevice]
        case .onDeviceOnly: [.onDevice]
        case .cloudOnly: [.cloud]
        }
    }
}

extension ModelRoute {
    public var kind: RouteKind {
        switch self {
        case .onDevice: .onDevice
        case .cloud: .cloud
        }
    }
}

/// One step of a routing plan: try a route, or skip it for a reason.
public enum RouteDecision: Hashable, Sendable {
    case attempt(ModelRoute)
    case skip(ModelRoute, FallbackReason)
}

/// Decides, per request, which models to try and in what order (docs/ARCHITECTURE.md §4.3).
///
/// Pure and synchronous: it sees only the mode, the cloud model name and the conditions. The
/// caller runs the plan and falls back to rules when every attempt fails.
public struct HybridRouter: Sendable {
    public init() {}

    public func plan(mode: InferenceMode, cloudModel: String, conditions: RoutingConditions) -> [RouteDecision] {
        let order: [ModelRoute] = mode.routeOrder.map { kind in
            switch kind {
            case .onDevice: .onDevice
            case .cloud: .cloud(model: cloudModel)
            }
        }
        return order.map { route in
            if let reason = blocker(for: route, conditions: conditions) {
                .skip(route, reason)
            } else {
                .attempt(route)
            }
        }
    }

    private func blocker(for route: ModelRoute, conditions: RoutingConditions) -> FallbackReason? {
        switch route {
        case .onDevice:
            if case .unavailable(let reason) = conditions.onDevice {
                return .onDeviceUnavailable(reason)
            }
            if !conditions.isForeground {
                return .appInBackground
            }
            if let tokens = conditions.onDeviceTokenEstimate,
               conditions.onDeviceContextSize > 0,
               tokens > conditions.onDeviceContextSize {
                return .promptTooLargeForOnDevice(tokens: tokens, limit: conditions.onDeviceContextSize)
            }
            return nil
        case .cloud:
            return conditions.isOnline ? nil : .offline
        }
    }
}
