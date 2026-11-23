import CoachKit
import Foundation

// Copy and tone for each dependency state. Calm, precise, no exclamation marks (PRODUCT.md §8).

extension AccountService.State {
    var summary: LocalizedStringResource {
        switch self {
        case .signedOut: "Not signed in"
        case .signingIn: "Signing in"
        case .signedIn(_, isAnonymous: true): "Anonymous account"
        case .signedIn: "Signed in"
        case .failed(.offline): "Offline, will retry"
        case .failed(.rateLimited): "Too many attempts, try later"
        case .failed(.providerDisabled): "Anonymous sign-in is off"
        case .failed(.unexpected(let code)): "Failed, code \(code)"
        }
    }

    var tone: StatusTone {
        switch self {
        case .signedOut, .signingIn: .inProgress
        case .signedIn: .positive
        case .failed(.offline): .caution
        case .failed: .critical
        }
    }
}

extension UserStore.State {
    var summary: LocalizedStringResource {
        switch self {
        case .idle: "Waiting for account"
        case .syncing: "Syncing"
        case .ready(pendingSync: true): "Saved here, syncing"
        case .ready(pendingSync: false): "Synced"
        case .failed(.permissionDenied): "Access denied"
        case .failed(.unavailable): "Offline, will retry"
        case .failed(.unexpected(let code)): "Failed, code \(code)"
        }
    }

    var tone: StatusTone {
        switch self {
        case .idle, .syncing: .inProgress
        case .ready(pendingSync: true): .caution
        case .ready(pendingSync: false): .positive
        case .failed(.unavailable): .caution
        case .failed: .critical
        }
    }
}

extension AppCheckStatus.State {
    var summary: LocalizedStringResource {
        switch self {
        case .unknown, .checking: "Checking"
        case .verified: "Verified"
        case .failed: "No token"
        }
    }

    var tone: StatusTone {
        switch self {
        case .unknown, .checking: .inProgress
        case .verified: .positive
        case .failed: .critical
        }
    }
}

extension RemoteConfigService.State {
    var summary: LocalizedStringResource {
        switch self {
        case .bundledDefaults: "Built-in defaults"
        case .fetching: "Fetching"
        case .active: "Up to date"
        case .fetchFailed: "Using last saved values"
        }
    }

    var tone: StatusTone {
        switch self {
        case .bundledDefaults, .fetching: .inProgress
        case .active: .positive
        case .fetchFailed: .caution
        }
    }
}

extension RoutingConditions.OnDeviceStatus {
    var summary: LocalizedStringResource {
        switch self {
        case .available: "Ready"
        case .unavailable(.deviceNotEligible): "Not supported on this device"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is off"
        case .unavailable(.modelNotReady): "Downloading"
        case .unavailable(.unknown): "Unavailable"
        }
    }

    var tone: StatusTone {
        switch self {
        case .available: .positive
        case .unavailable(.modelNotReady): .inProgress
        case .unavailable: .caution
        }
    }
}

extension CoachAttempt {
    /// One line of the routing trace, such as "Cloud (gemini-3.5-flash-lite) skipped: offline".
    var traceLine: LocalizedStringResource {
        switch (route, outcome) {
        case (.onDevice, .succeeded): "On device answered"
        case (.onDevice, .skipped(let reason)): "On device skipped: \(reason.summary)"
        case (.onDevice, .failed(let reason)): "On device failed: \(reason.summary)"
        case (.cloud(let model), .succeeded): "Cloud (\(model)) answered"
        case (.cloud(let model), .skipped(let reason)): "Cloud (\(model)) skipped: \(reason.summary)"
        case (.cloud(let model), .failed(let reason)): "Cloud (\(model)) failed: \(reason.summary)"
        }
    }
}

extension FallbackReason {
    var summary: LocalizedStringResource {
        switch self {
        case .onDeviceUnavailable(.deviceNotEligible): "device not supported"
        case .onDeviceUnavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is off"
        case .onDeviceUnavailable(.modelNotReady): "model downloading"
        case .onDeviceUnavailable(.unknown): "model unavailable"
        case .promptTooLargeForOnDevice(let tokens, let limit): "request too large (\(tokens) of \(limit) tokens)"
        case .appInBackground: "app in background"
        case .offline: "offline"
        case .timedOut: "timed out"
        case .guardrailViolation: "blocked by safety guardrails"
        case .refusal: "model declined"
        case .rateLimited: "rate limited"
        case .contextSizeExceeded: "context too large"
        case .unsupportedLanguage: "language not supported on device"
        case .unsupportedRequest: "request not supported by this model"
        case .modelNotFound: "model not found"
        case .serviceUnavailable: "service unavailable"
        case .networkFailure: "network error"
        case .cloudAPIError: "cloud API error"
        case .invalidResponse: "unreadable response"
        case .rejectedByRules: "answer broke Kesta's copy rules"
        case .cancelled: "cancelled"
        case .unexpectedError(let type): "unexpected error (\(type))"
        }
    }
}

extension CoachResult {
    /// How long the answer took, in one sentence. Where it came from is shown once, by the
    /// source mark on the route chain, so this line never repeats it.
    var answerSummary: LocalizedStringResource {
        guard let answered = attempts.first(where: { $0.outcome == .succeeded }) else {
            return "No model answered in time."
        }
        let time = answered.duration.formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
        return "Answered in \(time)."
    }
}
