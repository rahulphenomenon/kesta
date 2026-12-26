import Foundation
import Observation
import ProductKit
import RevenueCat
import StoreKit
import os

/// Kesta Pro: what it costs, whether the athlete has it, and buying it. The only file that knows
/// RevenueCat.
///
/// Purchases follow the account ID, so Kesta Pro is there on a new iPhone once the athlete signs
/// in, and a restore finds anything bought with the same Apple Account.
@MainActor
@Observable
final class PurchaseService {
    /// The entitlement in RevenueCat that every paid plan opens.
    static let entitlement = "premium"

    /// What the paywall can show.
    enum Offer: Equatable {
        case idle
        case loading
        case ready([PlanOption])
        case unavailable
    }

    /// One way to pay.
    struct PlanOption: Identifiable, Equatable {
        enum Period: String { case annual, monthly }
        let id: String
        let period: Period
        /// The price as the App Store shows it.
        let price: String
        /// For a year, what it comes to a month.
        var monthlyEquivalent: String?
        /// For a year, whole percent saved against paying monthly.
        var saving: Int?
        /// A free trial this athlete can still have.
        var trial: TrialLength?
    }

    /// The athlete's Kesta Pro, once they have it.
    struct Membership: Equatable {
        var period: PlanOption.Period?
        var isTrial: Bool
        var willRenew: Bool
        /// When it renews, or ends if it won't. `nil` for access without an end.
        var until: Date?
        /// Apple couldn't take the payment; access carries on for a while.
        var hasBillingIssue: Bool
    }

    enum PurchaseOutcome: Equatable {
        case purchased
        case cancelled
        /// Waiting for someone else's approval (Ask to Buy), or for the bank.
        case pending
        case failed(AnalyticsEvent.PurchaseFailure)
    }

    /// Kept `unknown` until the store has answered once. The SDK remembers the last answer on
    /// this iPhone, so someone who paid stays paid offline.
    private(set) var status: ProStatus = .unknown
    private(set) var membership: Membership?
    private(set) var offer: Offer = .idle
    private(set) var isBusy = false

    @ObservationIgnored private let apiKey: String?
    @ObservationIgnored private let analytics: any AnalyticsSink
    @ObservationIgnored private var packages: [String: Package] = [:]
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var accountID: String?
    /// Whether renewals and cancellations may be counted under the account's ID.
    @ObservationIgnored private var sharesUsage: Bool
    /// Called when the subscription changes. Set by the app environment.
    @ObservationIgnored var onChange: (() -> Void)?
    /// Called when a purchase Apple confirms can't be moved to the account, with the error's code.
    @ObservationIgnored var onClaimFailed: ((Int) -> Void)?
    /// Apple says this iPhone has paid, but it couldn't be moved to the account yet.
    @ObservationIgnored private var hasUnclaimedPurchase = false
    private let logger = Logger(subsystem: "app.kesta", category: "Purchases")

    init(apiKey: String?, analytics: any AnalyticsSink, sharesUsage: Bool) {
        self.apiKey = apiKey
        self.sharesUsage = sharesUsage
        self.analytics = analytics
    }

    var isAvailable: Bool { apiKey != nil }

    // MARK: - The account

    /// Connects purchases to an account. Called once signed in, and again when the account
    /// changes. Safe to repeat.
    func follow(accountID: String) async {
        guard let apiKey else { return }
        guard self.accountID != accountID else {
            if hasUnclaimedPurchase { await claimExistingPurchase() }
            return
        }
        if Purchases.isConfigured {
            status = .unknown
            membership = nil
            do {
                receive(try await Purchases.shared.logIn(accountID).customerInfo)
            } catch {
                // Asked again at the next launch or reconnect; nothing is held back meanwhile.
                logger.error("Couldn't move purchases to the account: \(Self.failure(error).rawValue, privacy: .public)")
                return
            }
        } else {
            #if DEBUG
            Purchases.logLevel = .warn
            #else
            Purchases.logLevel = .error
            #endif
            Purchases.configure(
                with: Configuration.Builder(withAPIKey: apiKey)
                    .with(appUserID: accountID)
                    // Answers are signed; a tampered one is ignored rather than trusted.
                    .with(entitlementVerificationMode: .informational)
                    .with(deviceIdentifierCollectionMode: .functional)
                    .build()
            )
        }
        self.accountID = accountID
        attribute()
        if updates == nil {
            updates = Task { [weak self] in
                for await info in Purchases.shared.customerInfoStream {
                    self?.receive(info)
                }
            }
        }
        if let info = try? await Purchases.shared.customerInfo() { receive(info) }
        await claimExistingPurchase()
    }

    /// The athlete's choice about sharing usage, in Settings.
    func setSharing(_ on: Bool) {
        sharesUsage = on
        if accountID != nil { attribute() }
    }

    /// RevenueCat sends renewals and cancellations to PostHog. They join the person's other events
    /// only when usage is shared. Without an ID RevenueCat would send the account's own, so
    /// everyone who doesn't share is counted together under one name.
    private func attribute() {
        guard let accountID else { return }
        Purchases.shared.attribution.setPostHogUserID(sharesUsage ? accountID : "not-sharing")
    }

    /// The Apple Account may already have Kesta Pro from another iPhone, an earlier install or an
    /// earlier version. Moves it here without asking for anything.
    private func claimExistingPurchase() async {
        guard status != .pro else { return }
        var hasOne = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.revocationDate == nil { hasOne = true }
        }
        guard hasOne else {
            hasUnclaimedPurchase = false
            return
        }
        // Until it's moved, nothing is held back from someone who has paid.
        hasUnclaimedPurchase = true
        if status == .free { status = .unknown }
        do {
            let info = try await Purchases.shared.syncPurchases()
            hasUnclaimedPurchase = false
            receive(info)
        } catch {
            let failure = Self.failure(error)
            logger.notice("Couldn't sync an existing purchase: \(failure.rawValue, privacy: .public)")
            if failure != .offline { onClaimFailed?((error as NSError).code) }
        }
    }

    private func receive(_ info: CustomerInfo) {
        defer { onChange?() }
        let entitlement = info.entitlements[Self.entitlement]
        guard let entitlement, entitlement.isActive, entitlement.verification != .failed else {
            status = hasUnclaimedPurchase ? .unknown : .free
            membership = nil
            return
        }
        hasUnclaimedPurchase = false
        status = .pro
        membership = Membership(
            period: Self.period(ofProduct: entitlement.productIdentifier),
            isTrial: entitlement.periodType == .trial,
            willRenew: entitlement.willRenew,
            until: entitlement.expirationDate,
            hasBillingIssue: entitlement.billingIssueDetectedAt != nil
        )
    }

    // MARK: - What's for sale

    /// Loads the plans and prices. Quick after the first time.
    func loadOffer() async {
        guard isAvailable, Purchases.isConfigured else {
            offer = .unavailable
            return
        }
        if case .ready = offer {} else { offer = .loading }
        do {
            guard let current = try await Purchases.shared.offerings().current else {
                offer = .unavailable
                logger.error("RevenueCat has no current offering")
                return
            }
            let sold = [current.annual, current.monthly].compactMap(\.self)
            let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: sold)
            let trials = Set(eligibility.compactMap { $0.value.status == .eligible ? $0.key.identifier : nil })
            packages = Dictionary(sold.map { ($0.identifier, $0) }) { first, _ in first }
            let options = [
                current.annual.map { Self.annual($0, against: current.monthly, trial: trials.contains($0.identifier)) },
                current.monthly.map { Self.monthly($0, trial: trials.contains($0.identifier)) },
            ].compactMap(\.self)
            offer = options.isEmpty ? .unavailable : .ready(options)
        } catch {
            // Prices already on screen are still right; keep them.
            if case .ready = offer { return }
            offer = .unavailable
            logger.notice("Couldn't load prices: \(Self.failure(error).rawValue, privacy: .public)")
        }
    }

    private static func annual(_ package: Package, against monthly: Package?, trial: Bool) -> PlanOption {
        let product = package.storeProduct
        let comparable = monthly?.storeProduct.currencyCode == product.currencyCode ? monthly?.storeProduct : nil
        return PlanOption(
            id: package.identifier,
            period: .annual,
            price: product.localizedPriceString,
            monthlyEquivalent: product.priceFormatter?.string(from: PlanPricing.monthlyEquivalent(ofAnnual: product.price) as NSDecimalNumber),
            saving: comparable.flatMap { PlanPricing.annualSaving(annual: product.price, monthly: $0.price) },
            trial: trial ? freeTrial(of: product) : nil
        )
    }

    private static func monthly(_ package: Package, trial: Bool) -> PlanOption {
        let product = package.storeProduct
        return PlanOption(id: package.identifier, period: .monthly, price: product.localizedPriceString, trial: trial ? freeTrial(of: product) : nil)
    }

    private static func freeTrial(of product: StoreProduct) -> TrialLength? {
        guard let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial else { return nil }
        let count = intro.subscriptionPeriod.value * max(1, intro.numberOfPeriods)
        return switch intro.subscriptionPeriod.unit {
        case .day: TrialLength(value: count, unit: .day)
        case .week: TrialLength(value: count, unit: .week)
        case .month: TrialLength(value: count, unit: .month)
        case .year: TrialLength(value: count, unit: .year)
        @unknown default: nil
        }
    }

    private static func period(ofProduct id: String) -> PlanOption.Period? {
        let id = id.lowercased()
        if id.contains("annual") || id.contains("year") { return .annual }
        if id.contains("month") { return .monthly }
        return nil
    }

    // MARK: - Buying

    func purchase(_ option: PlanOption) async -> PurchaseOutcome {
        guard !isBusy else { return .cancelled }
        guard let package = packages[option.id] else { return .failed(.unavailable) }
        isBusy = true
        defer { isBusy = false }
        let plan = option.period.rawValue
        analytics.track(.purchaseStarted(plan: plan, trial: option.trial != nil))
        let outcome = await buy(package)
        switch outcome {
        case .purchased: analytics.track(.purchaseFinished(plan: plan, trial: option.trial != nil))
        case .cancelled: analytics.track(.purchaseCancelled(plan: plan))
        case .pending: analytics.track(.purchasePending(plan: plan))
        case .failed(let reason): analytics.track(.purchaseFailed(plan: plan, reason: reason))
        }
        return outcome
    }

    private func buy(_ package: Package) async -> PurchaseOutcome {
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return .cancelled }
            receive(result.customerInfo)
            // Paid, but the entitlement isn't attached to the product in RevenueCat.
            if status != .pro { logger.fault("A purchase finished without opening Kesta Pro") }
            return status == .pro ? .purchased : .failed(.unknown)
        } catch {
            switch error as? ErrorCode {
            case .purchaseCancelledError: return .cancelled
            case .paymentPendingError: return .pending
            case .productAlreadyPurchasedError:
                return await restore() == true ? .purchased : .failed(.store)
            default: return .failed(Self.failure(error))
            }
        }
    }

    /// Looks for Kesta Pro bought with this Apple Account. `nil` when the store couldn't answer.
    func restore() async -> Bool? {
        guard Purchases.isConfigured else { return nil }
        do {
            receive(try await Purchases.shared.restorePurchases())
            analytics.track(.purchasesRestored(found: status == .pro))
            return status == .pro
        } catch {
            logger.notice("Restore failed: \(Self.failure(error).rawValue, privacy: .public)")
            return nil
        }
    }

    private static func failure(_ error: any Error) -> AnalyticsEvent.PurchaseFailure {
        switch error as? ErrorCode {
        case .networkError, .offlineConnectionError, .productRequestTimedOut: .offline
        case .purchaseNotAllowedError, .insufficientPermissionsError: .notAllowed
        case .productNotAvailableForPurchaseError, .configurationError, .invalidCredentialsError: .unavailable
        case .storeProblemError, .purchaseInvalidError, .invalidReceiptError: .store
        case .receiptInUseByOtherSubscriberError, .receiptAlreadyInUseError, .purchaseBelongsToOtherUser: .otherAccount
        default: .unknown
        }
    }

    #if DEBUG
    /// Previews: a state without a store.
    func show(status: ProStatus, membership: Membership? = nil, offer: Offer) {
        self.status = status
        self.membership = membership
        self.offer = offer
    }
    #endif
}
