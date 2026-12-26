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
    case onboardingStepReached(OnboardingStep)
    case onboardingCompleted(seconds: Int, planSource: AnswerSource)
    case cloudCoachingAnswered(allowed: Bool, place: Place)

    // Training
    /// `number` counts this athlete's sessions, from 1.
    case sessionStarted(SessionKind, archetype: String, mode: String, plannedMinutes: Int, number: Int)
    case sessionFinished(FinishedSession)
    case sessionResumed
    case sessionDiscarded
    case planChanged(by: PlanChanger)
    case planChangeUndone
    case newPlanStarted
    case workoutBuilt

    // Coach
    case coachMessageSent
    case coachReplied(source: AnswerSource, milliseconds: Int, changedPlan: Bool, unanswered: Bool)
    /// Talking to Kai during a session. Never why, only whether the session changed.
    case sessionCoached(source: AnswerSource, milliseconds: Int, changedSession: Bool)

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
    case reminderOpened(Reminder)
    case glassesLinked
    case dataDeleted

    // Where people go
    case tabOpened(Tab)

    // What went wrong
    case problemHit(Problem)

    /// A finished session, without anything it measured.
    public struct FinishedSession: Hashable, Sendable {
        public var kind: SessionKind
        public var archetype: String
        public var mode: String
        public var plannedMinutes: Int
        public var minutes: Int
        public var number: Int
        public var endedEarly: Bool
        /// Whether the rest of it changed on the way, for any reason.
        public var adapted: Bool
        /// Whether a real sensor was connected. Never what it read.
        public var hadSensor: Bool

        public init(kind: SessionKind, archetype: String, mode: String, plannedMinutes: Int, minutes: Int, number: Int, endedEarly: Bool, adapted: Bool, hadSensor: Bool) {
            self.kind = kind
            self.archetype = archetype
            self.mode = mode
            self.plannedMinutes = plannedMinutes
            self.minutes = minutes
            self.number = number
            self.endedEarly = endedEarly
            self.adapted = adapted
            self.hadSensor = hadSensor
        }
    }

    /// The steps of onboarding, in the order they're asked. Which one was reached, never what
    /// was answered.
    public enum OnboardingStep: String, CaseIterable, Sendable {
        case age, goal, equipment, healthAccess = "health_access", fitness, body, heartRates = "heart_rates", schedule, safety
        case cloudCoaching = "cloud_coaching", plan
    }

    public enum Reminder: String, CaseIterable, Sendable {
        case training, trialEnding = "trial_ending"
    }

    /// Failures the athlete may not see, but that Kesta has to know about. Being offline isn't one.
    public enum Problem: String, CaseIterable, Sendable {
        /// No account could be made or restored.
        case signIn = "sign_in"
        /// The server refused the training data.
        case sync
        /// A finished session couldn't be saved on the iPhone.
        case sessionNotSaved = "session_not_saved"
        /// Apple Health stopped recording, or didn't save the workout.
        case healthRecording = "health_recording"
        /// Someone who paid couldn't be matched with their purchase.
        case purchaseNotMoved = "purchase_not_moved"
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
        case .workoutBuilt: "workout_built"
        case .coachMessageSent: "coach_message_sent"
        case .coachReplied: "coach_replied"
        case .sessionCoached: "session_coached"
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
        case .reminderOpened: "reminder_opened"
        case .glassesLinked: "glasses_linked"
        case .dataDeleted: "data_deleted"
        case .tabOpened: "tab_opened"
        case .problemHit: "problem_hit"
        }
    }

    public var properties: [String: AnalyticsValue] {
        switch self {
        case .onboardingStarted, .sessionResumed, .sessionDiscarded, .planChangeUndone, .newPlanStarted, .workoutBuilt,
             .coachMessageSent, .glassesLinked, .dataDeleted:
            [:]
        case .onboardingStepReached(let step):
            ["step": .string(step.rawValue)]
        case .onboardingCompleted(let seconds, let source):
            ["seconds": .int(seconds), "plan_source": .string(source.rawValue)]
        case .cloudCoachingAnswered(let allowed, let place):
            ["allowed": .bool(allowed), "place": .string(place.rawValue)]
        case .sessionStarted(let kind, let archetype, let mode, let minutes, let number):
            ["kind": .string(kind.rawValue), "archetype": .string(archetype), "mode": .string(mode), "planned_minutes": .int(minutes), "number": .int(number)]
        case .sessionFinished(let session):
            [
                "kind": .string(session.kind.rawValue), "archetype": .string(session.archetype), "mode": .string(session.mode),
                "planned_minutes": .int(session.plannedMinutes), "minutes": .int(session.minutes), "number": .int(session.number),
                "ended_early": .bool(session.endedEarly), "adapted": .bool(session.adapted), "had_sensor": .bool(session.hadSensor),
            ]
        case .planChanged(let changer):
            ["by": .string(changer.rawValue)]
        case .coachReplied(let source, let milliseconds, let changedPlan, let unanswered):
            ["source": .string(source.rawValue), "milliseconds": .int(milliseconds), "changed_plan": .bool(changedPlan), "unanswered": .bool(unanswered)]
        case .sessionCoached(let source, let milliseconds, let changedSession):
            ["source": .string(source.rawValue), "milliseconds": .int(milliseconds), "changed_session": .bool(changedSession)]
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
        case .reminderOpened(let reminder):
            ["reminder": .string(reminder.rawValue)]
        case .tabOpened(let tab):
            ["tab": .string(tab.rawValue)]
        case .problemHit(let problem):
            ["problem": .string(problem.rawValue)]
        }
    }
}

/// What every event carries, so any number can be split by it: who pays, where, and whether they
/// had the app before. Closed, like the events, and without anything about the athlete's health.
public struct AnalyticsContext: Hashable, Sendable {
    public enum Access: String, CaseIterable, Sendable {
        case unknown, free, trial, pro
    }

    public enum CloudCoaching: String, CaseIterable, Sendable {
        case notAsked = "not_asked", allowed, declined
    }

    public var access: Access
    public var cloudCoaching: CloudCoaching
    /// The country in the iPhone's settings. Kesta doesn't look up where anyone is.
    public var region: String?
    public var remindersOn: Bool
    /// The app was updated from an earlier version, not newly installed.
    public var isUpdate: Bool

    public init(access: Access, cloudCoaching: CloudCoaching, region: String?, remindersOn: Bool, isUpdate: Bool) {
        self.access = access
        self.cloudCoaching = cloudCoaching
        self.region = region
        self.remindersOn = remindersOn
        self.isUpdate = isUpdate
    }

    public var properties: [String: AnalyticsValue] {
        [
            "access": .string(access.rawValue), "cloud_coaching": .string(cloudCoaching.rawValue), "region": .string(region ?? "unknown"),
            "reminders_on": .bool(remindersOn), "is_update": .bool(isUpdate),
        ]
    }
}

/// Where events go. The app uses the PostHog one; previews and tests use none.
public protocol AnalyticsSink: Sendable {
    func track(_ event: AnalyticsEvent)
    /// Ties events to the account's random ID. Never an email or a name. A different ID than last
    /// time starts a new person: two accounts are never mixed.
    func identify(_ accountID: String)
    /// What every event from now on carries.
    func describe(_ context: AnalyticsContext)
    /// Forgets who this is, when the account is deleted or changes.
    func reset()
    func setSharing(_ on: Bool)
}

public struct NoAnalytics: AnalyticsSink {
    public init() {}
    public func track(_ event: AnalyticsEvent) {}
    public func identify(_ accountID: String) {}
    public func describe(_ context: AnalyticsContext) {}
    public func reset() {}
    public func setSharing(_ on: Bool) {}
}
