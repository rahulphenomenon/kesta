import Foundation
import ProductKit
import Testing

struct AccessPolicyTests {
    private func policy(_ status: ProStatus, enabled: Bool = true, free: Int = 3, finished: Int) -> AccessPolicy {
        AccessPolicy(status: status, isPaywallEnabled: enabled, freeSessions: free, finishedSessions: finished)
    }

    @Test(arguments: ProFeature.allCases)
    func freeSessionsOpenEverything(feature: ProFeature) {
        #expect(policy(.free, finished: 0).allows(feature))
        #expect(policy(.free, finished: 2).allows(feature))
        #expect(!policy(.free, finished: 3).allows(feature))
        #expect(!policy(.free, finished: 40).allows(feature))
    }

    @Test(arguments: ProFeature.allCases)
    func proOpensEverything(feature: ProFeature) {
        #expect(policy(.pro, finished: 400).allows(feature))
    }

    /// Someone who may have paid is never turned away because the store didn't answer.
    @Test(arguments: ProFeature.allCases)
    func failsOpen(feature: ProFeature) {
        #expect(policy(.unknown, finished: 400).allows(feature))
        #expect(policy(.free, enabled: false, finished: 400).allows(feature))
    }

    @Test func countsFreeSessionsOnlyWhenTheyMatter() {
        #expect(policy(.free, finished: 1).freeSessionsLeft == 2)
        #expect(policy(.free, finished: 9).freeSessionsLeft == 0)
        #expect(policy(.pro, finished: 1).freeSessionsLeft == nil)
        #expect(policy(.unknown, finished: 1).freeSessionsLeft == nil)
        #expect(policy(.free, enabled: false, finished: 1).freeSessionsLeft == nil)
    }

    @Test func badRemoteValuesAreHarmless() {
        #expect(policy(.free, free: -4, finished: 0).freeSessionsLeft == 0)
    }
}

struct PlanPricingTests {
    @Test func roundsAgainstKesta() throws {
        let annual = try #require(Decimal(string: "59.99"))
        let monthly = try #require(Decimal(string: "9.99"))
        #expect(PlanPricing.monthlyEquivalent(ofAnnual: annual) == Decimal(string: "5.00"))
        // 49.96% is said as 49, never 50.
        #expect(PlanPricing.annualSaving(annual: annual, monthly: monthly) == 49)
    }

    @Test func saysNothingWithoutASaving() {
        #expect(PlanPricing.annualSaving(annual: 120, monthly: 10) == nil)
        #expect(PlanPricing.annualSaving(annual: 130, monthly: 10) == nil)
        #expect(PlanPricing.annualSaving(annual: 118, monthly: 10) == nil)
        #expect(PlanPricing.annualSaving(annual: 0, monthly: 10) == nil)
    }
}

struct AnalyticsConsentTests {
    @Test func aChoiceAlwaysWins() {
        #expect(!AnalyticsConsent.sharing(choice: false, region: "US"))
        #expect(AnalyticsConsent.sharing(choice: true, region: "DE"))
    }

    @Test func asksFirstWhereTheLawDoes() {
        #expect(AnalyticsConsent.sharing(choice: nil, region: "US"))
        for region in ["DE", "GB", "ch", nil] {
            #expect(!AnalyticsConsent.sharing(choice: nil, region: region))
        }
    }
}
