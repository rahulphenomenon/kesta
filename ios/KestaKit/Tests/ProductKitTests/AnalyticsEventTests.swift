import ProductKit
import Testing

struct AnalyticsEventTests {
    private static let everyEvent: [AnalyticsEvent] = [
        .onboardingStarted, .onboardingStepReached(.goal), .onboardingCompleted(seconds: 90, planSource: .rules),
        .cloudCoachingAnswered(allowed: true, place: .onboarding),
        .sessionStarted(.planned, archetype: "tempo", mode: "treadmill", plannedMinutes: 40, number: 1),
        .sessionFinished(.init(kind: .built, archetype: "custom", mode: "rower", plannedMinutes: 40, minutes: 31, number: 2, endedEarly: false, adapted: true, hadSensor: false)),
        .sessionResumed, .sessionDiscarded, .planChanged(by: .coach), .planChangeUndone, .newPlanStarted, .workoutBuilt,
        .coachMessageSent, .coachReplied(source: .onDevice, milliseconds: 900, changedPlan: false, unanswered: false),
        .sessionCoached(source: .rules, milliseconds: 0, changedSession: true),
        .paywallShown(.session), .paywallClosed(.session, purchased: false), .paywallUnavailable(.coach),
        .purchaseStarted(plan: "annual", trial: true), .purchaseFinished(plan: "annual", trial: true),
        .purchaseCancelled(plan: "monthly"), .purchasePending(plan: "monthly"),
        .purchaseFailed(plan: "monthly", reason: .offline), .purchasesRestored(found: true),
        .accountLinked(place: .settings, joinedExisting: false), .accountLinkFailed(place: .settings),
        .remindersChanged(on: true, place: .onboarding), .reminderOpened(.training), .glassesLinked, .dataDeleted, .tabOpened(.plan),
        .problemHit(.sync),
    ]

    @Test func namesAreUniqueSnakeCase() {
        let names = Self.everyEvent.map(\.name)
        #expect(Set(names).count == names.count)
        for name in names + Self.everyEvent.flatMap(\.properties.keys) {
            #expect(name.allSatisfy { $0.isLowercase || $0 == "_" }, "\(name)")
        }
    }

    private static let context = AnalyticsContext(access: .trial, cloudCoaching: .declined, region: "GB", remindersOn: true, isUpdate: false)

    /// An event's own property would silently win over what every event carries.
    @Test func contextNeverClashesWithAnEvent() {
        let shared = Set(Self.context.properties.keys)
        for event in Self.everyEvent {
            #expect(shared.isDisjoint(with: event.properties.keys), "\(event.name)")
        }
    }

    /// Health values never leave in analytics (docs/PRIVACY.md).
    @Test func noPropertyNamesAHealthValue() {
        let forbidden = ["heart", "bpm", "vo2", "fitness", "age", "sex", "weight", "height", "rating", "injury", "condition", "text", "message", "latitude", "longitude", "email"]
        for key in Self.everyEvent.flatMap(\.properties.keys) + Self.context.properties.keys {
            for word in key.split(separator: "_") {
                #expect(!forbidden.contains(String(word)), "\(key)")
            }
        }
    }
}
