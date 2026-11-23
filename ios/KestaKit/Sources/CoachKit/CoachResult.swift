import Foundation

/// A model the router can send a request to.
public enum ModelRoute: Hashable, Sendable, Codable {
    /// Apple's on-device foundation model.
    case onDevice
    /// Gemini in the cloud through Firebase AI Logic, by model name.
    case cloud(model: String)
}

/// Which path produced a coach output. Recorded on every result and shown as the badge.
public enum CoachSource: Hashable, Sendable, Codable {
    case onDevice
    case cloud(model: String)
    /// No model answered; deterministic templates or rule defaults did.
    case rules

    init(_ route: ModelRoute) {
        switch route {
        case .onDevice: self = .onDevice
        case .cloud(let model): self = .cloud(model: model)
        }
    }
}

/// Why the router skipped a route or moved on from it.
public enum FallbackReason: Hashable, Sendable, Codable {
    case onDeviceUnavailable(OnDeviceUnavailability)
    case promptTooLargeForOnDevice(tokens: Int, limit: Int)
    case appInBackground
    case offline
    case timedOut
    case guardrailViolation
    case refusal
    case rateLimited
    case contextSizeExceeded
    /// The on-device model doesn't support the user's language or locale.
    case unsupportedLanguage
    /// The model doesn't support something the request needs, such as a generation guide.
    case unsupportedRequest
    case modelNotFound
    case serviceUnavailable
    case networkFailure
    case cloudAPIError
    /// The model's response couldn't be decoded into the requested structure.
    case invalidResponse
    /// The model answered, but the answer broke Kesta's output rules.
    case rejectedByRules
    case cancelled
    /// An error the router has no specific mapping for. Carries the error's type name only,
    /// never its message, so no prompt or health data can leak into logs or the UI.
    case unexpectedError(type: String)
}

/// Why the on-device model can't be used.
public enum OnDeviceUnavailability: Hashable, Sendable, Codable {
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unknown
}

/// What happened to one route while serving a request.
public struct CoachAttempt: Hashable, Sendable, Codable {
    public enum Outcome: Hashable, Sendable, Codable {
        case succeeded
        case skipped(FallbackReason)
        case failed(FallbackReason)
    }

    public let route: ModelRoute
    public let outcome: Outcome
    /// Wall-clock time spent on the attempt. Zero for skipped routes.
    public let duration: Duration

    public init(route: ModelRoute, outcome: Outcome, duration: Duration = .zero) {
        self.route = route
        self.outcome = outcome
        self.duration = duration
    }
}

/// A coach output plus how it was produced. Every call site shows `source` as a badge.
public struct CoachResult<Value: Sendable>: Sendable {
    public let value: Value
    public let source: CoachSource
    public let task: CoachTask
    public let promptVersion: Int
    /// Every route the router considered, in order, including the one that answered.
    public let attempts: [CoachAttempt]

    public init(value: Value, source: CoachSource, task: CoachTask, promptVersion: Int, attempts: [CoachAttempt]) {
        self.value = value
        self.source = source
        self.task = task
        self.promptVersion = promptVersion
        self.attempts = attempts
    }
}

extension CoachResult: Equatable where Value: Equatable {}
