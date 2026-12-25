import ProductKit
import Testing

struct AnalyticsEventTests {
    private static let everyEvent: [AnalyticsEvent] = [
        .onboardingStarted, .onboardingStepReached(.goal), .onboardingCompleted(seconds: 90, planSource: .rules),
        .cloudCoachingAnswered(allowed: true, place: .onboarding),
        .sessionStarted(.planned, archetype: "tempo", mode: "treadmill", plannedMinutes: 40, isFirst: true),
        .sessionFinished(.built, archetype: "custom", mode: "rower", minutes: 31, endedEarly: false),
        .sessionResumed, .sessionDiscarded, .planChanged(by: .coach), .planChangeUndone, .newPlanStarted,
        .coachMessageSent, .coachReplied(source: .onDevice, milliseconds: 900, changedPlan: false),
        .paywallShown(.session), .paywallClosed(.session, purchased: false), .paywallUnavailable(.coach),
        .purchaseStarted(plan: "annual", trial: true), .purchaseFinished(plan: "annual", trial: true),
        .purchaseCancelled(plan: "monthly"), .purchasePending(plan: "monthly"),
        .purchaseFailed(plan: "monthly", reason: .offline), .purchasesRestored(found: true),
        .accountLinked(place: .settings, joinedExisting: false), .accountLinkFailed(place: .settings),
        .remindersChanged(on: true, place: .onboarding), .glassesLinked, .dataDeleted, .tabOpened(.plan),
    ]

    @Test func namesAreUniqueSnakeCase() {
        let names = Self.everyEvent.map(\.name)
        #expect(Set(names).count == names.count)
        for name in names + Self.everyEvent.flatMap(\.properties.keys) {
            #expect(name.allSatisfy { $0.isLowercase || $0 == "_" }, "\(name)")
        }
    }

    /// Health values never leave in analytics (docs/PRIVACY.md).
    @Test func noPropertyNamesAHealthValue() {
        let forbidden = ["heart", "bpm", "vo2", "fitness", "age", "sex", "weight", "height", "rating", "injury", "condition", "text", "message", "latitude", "longitude", "email"]
        for key in Self.everyEvent.flatMap(\.properties.keys) {
            for word in key.split(separator: "_") {
                #expect(!forbidden.contains(String(word)), "\(key)")
            }
        }
    }
}
