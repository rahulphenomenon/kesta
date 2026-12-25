import Foundation

/// A value an event may carry.
public enum AnalyticsValue: Hashable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)
}

/// Everything Kesta measures about how it's used, and nothing else.
///
/// The catalogue is closed on purpose: a screen can't send a stray property. No event carries a
/// health value (heart rate, fitness, age, sex, weight, health flags, how a session felt), a
/// place, a name, or a word the athlete typed or said.
public enum AnalyticsEvent: Hashable, Sendable {
    // Getting started
    case onboardingStarted
    case onboardingStepReached(OnboardingMilestone)
    case onboardingCompleted(seconds: Int, planSource: AnswerSource)
    case cloudCoachingAnswered(allowed: Bool, place: Place)

    // Training
    case sessionStarted(SessionKind, archetype: String, mode: String, plannedMinutes: Int, isFirst: Bool)
    case sessionFinished(SessionKind, archetype: String, mode: String, minutes: Int, endedEarly: Bool)
    case sessionResumed
    case sessionDiscarded
    case planChanged(by: PlanChanger)
    case planChangeUndone
    case newPlanStarted

    // Coach
    case coachMessageSent
    case coachReplied(source: AnswerSource, milliseconds: Int, changedPlan: Bool)

    // Paying
    case paywallShown(PaywallTrigger)
    case paywallClosed(PaywallTrigger, purchased: Bool)
    case paywallUnavailable(PaywallTrigger)
    case purchaseStarted(plan: String, trial: Bool)
    case purchaseFinished(plan: String, trial: Bool)
    case purchaseCancelled(plan: String)
    case purchasePending(plan: String)
    case purchaseFailed(plan: String, reason: PurchaseFailure)
    case purchasesRestored(found: Bool)

    // The account and settings
    case accountLinked(place: Place, joinedExisting: Bool)
    case accountLinkFailed(place: Place)
    case remindersChanged(on: Bool, place: Place)
    case glassesLinked
    case dataDeleted

    // Where people go
    case tabOpened(Tab)

    public enum OnboardingMilestone: String, CaseIterable, Sendable {
        case goal, basics, health, fitness, schedule, equipment, building, plan
    }

    public enum AnswerSource: String, CaseIterable, Sendable {
        case cloud, onDevice = "on_device", rules
    }

    public enum SessionKind: String, CaseIterable, Sendable {
        case planned, fitnessTest = "fitness_test", built
    }

    public enum PlanChanger: String, CaseIterable, Sendable {
        case athlete, coach, rules
    }

    public enum PaywallTrigger: String, CaseIterable, Sendable {
        case onboarding, session, coach, newPlan = "new_plan", settings
    }

    public enum PurchaseFailure: String, CaseIterable, Sendable {
        case offline, notAllowed = "not_allowed", unavailable, store, otherAccount = "other_account", unknown
    }

    public enum Place: String, CaseIterable, Sendable {
        case onboarding, today, coach, settings, paywall, launch
    }

    public enum Tab: String, CaseIterable, Sendable {
        case train, coach, progress, plan
    }

    public var name: String {
        switch self {
        case .onboardingStarted: "onboarding_started"
        case .onboardingStepReached: "onboarding_step_reached"
        case .onboardingCompleted: "onboarding_completed"
        case .cloudCoachingAnswered: "cloud_coaching_answered"
        case .sessionStarted: "session_started"
        case .sessionFinished: "session_finished"
        case .sessionResumed: "session_resumed"
        case .sessionDiscarded: "session_discarded"
        case .planChanged: "plan_changed"
        case .planChangeUndone: "plan_change_undone"
        case .newPlanStarted: "new_plan_started"
        case .coachMessageSent: "coach_message_sent"
        case .coachReplied: "coach_replied"
        case .paywallShown: "paywall_shown"
        case .paywallClosed: "paywall_closed"
        case .paywallUnavailable: "paywall_unavailable"
        case .purchaseStarted: "purchase_started"
        case .purchaseFinished: "purchase_finished"
        case .purchaseCancelled: "purchase_cancelled"
        case .purchasePending: "purchase_pending"
        case .purchaseFailed: "purchase_failed"
        case .purchasesRestored: "purchases_restored"
        case .accountLinked: "account_linked"
        case .accountLinkFailed: "account_link_failed"
        case .remindersChanged: "reminders_changed"
        case .glassesLinked: "glasses_linked"
        case .dataDeleted: "data_deleted"
        case .tabOpened: "tab_opened"
        }
    }

    public var properties: [String: AnalyticsValue] {
        switch self {
        case .onboardingStarted, .sessionResumed, .sessionDiscarded, .planChangeUndone, .newPlanStarted,
             .coachMessageSent, .glassesLinked, .dataDeleted:
            [:]
        case .onboardingStepReached(let step):
            ["step": .string(step.rawValue)]
        case .onboardingCompleted(let seconds, let source):
            ["seconds": .int(seconds), "plan_source": .string(source.rawValue)]
        case .cloudCoachingAnswered(let allowed, let place):
            ["allowed": .bool(allowed), "place": .string(place.rawValue)]
        case .sessionStarted(let kind, let archetype, let mode, let minutes, let isFirst):
            ["kind": .string(kind.rawValue), "archetype": .string(archetype), "mode": .string(mode), "planned_minutes": .int(minutes), "is_first": .bool(isFirst)]
        case .sessionFinished(let kind, let archetype, let mode, let minutes, let endedEarly):
            ["kind": .string(kind.rawValue), "archetype": .string(archetype), "mode": .string(mode), "minutes": .int(minutes), "ended_early": .bool(endedEarly)]
        case .planChanged(let changer):
            ["by": .string(changer.rawValue)]
        case .coachReplied(let source, let milliseconds, let changedPlan):
            ["source": .string(source.rawValue), "milliseconds": .int(milliseconds), "changed_plan": .bool(changedPlan)]
        case .paywallShown(let trigger), .paywallUnavailable(let trigger):
            ["trigger": .string(trigger.rawValue)]
        case .paywallClosed(let trigger, let purchased):
            ["trigger": .string(trigger.rawValue), "purchased": .bool(purchased)]
        case .purchaseStarted(let plan, let trial), .purchaseFinished(let plan, let trial):
            ["plan": .string(plan), "trial": .bool(trial)]
        case .purchaseCancelled(let plan), .purchasePending(let plan):
            ["plan": .string(plan)]
        case .purchaseFailed(let plan, let reason):
            ["plan": .string(plan), "reason": .string(reason.rawValue)]
        case .purchasesRestored(let found):
            ["found": .bool(found)]
        case .accountLinked(let place, let joinedExisting):
            ["place": .string(place.rawValue), "joined_existing": .bool(joinedExisting)]
        case .accountLinkFailed(let place):
            ["place": .string(place.rawValue)]
        case .remindersChanged(let on, let place):
            ["on": .bool(on), "place": .string(place.rawValue)]
        case .tabOpened(let tab):
            ["tab": .string(tab.rawValue)]
        }
    }
}

/// Where events go. The app uses the PostHog one; previews and tests use none.
public protocol AnalyticsSink: Sendable {
    func track(_ event: AnalyticsEvent)
    /// Ties events to the account's random ID. Never an email or a name.
    func identify(_ accountID: String)
    /// Forgets who this is, when the account is deleted or changes.
    func reset()
    func setSharing(_ on: Bool)
}

public struct NoAnalytics: AnalyticsSink {
    public init() {}
    public func track(_ event: AnalyticsEvent) {}
    public func identify(_ accountID: String) {}
    public func reset() {}
    public func setSharing(_ on: Bool) {}
}
