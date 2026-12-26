import ProductKit
import StoreKit
import SwiftUI

/// Settings → Kesta Pro: what the athlete has, and the way to get, manage or restore it.
struct ProSettingsSection: View {
    let environment: AppEnvironment
    @State private var paywall: PaywallRequest?
    @State private var managing = false
    @State private var restore: Restore = .idle

    private enum Restore: Equatable { case idle, looking, none, unreachable }

    var body: some View {
        if environment.purchases.status == .pro {
            SettingsGroup("kesta pro", footer: memberFooter) {
                ValueRow(title: "Kesta Pro", value: planName)
                Hairline()
                ActionRow(title: "Manage subscription") { managing = true }
            }
            .manageSubscriptionsSheet(isPresented: $managing)
        } else if environment.access.isOffered {
            SettingsGroup("kesta pro", footer: freeFooter) {
                Button {
                    paywall = PaywallRequest(trigger: .settings)
                } label: {
                    ChevronRow(title: "See Kesta Pro")
                }
                .buttonStyle(.plain)
                Hairline()
                ActionRow(title: "Restore purchases", action: restorePurchases)
                    .disabled(restore == .looking)
            }
            .sheet(item: $paywall) { request in
                environment.paywall(for: request)
            }
        }
    }

    private var planName: LocalizedStringResource {
        guard let membership = environment.purchases.membership else { return "on" }
        if membership.isTrial { return "free trial" }
        return switch membership.period {
        case .annual?: "yearly"
        case .monthly?: "monthly"
        case nil: "on"
        }
    }

    private var memberFooter: LocalizedStringResource? {
        guard let membership = environment.purchases.membership else { return nil }
        if membership.hasBillingIssue { return "Apple couldn't take your last payment. Check your payment method under Manage subscription." }
        guard let until = membership.until?.formatted(.dateTime.day().month(.wide).year()) else { return nil }
        if membership.isTrial, membership.willRenew { return "Free until \(until), then it becomes a paid plan." }
        return membership.willRenew ? "Renews \(until)." : "Ends \(until). It won't renew."
    }

    private var freeFooter: LocalizedStringResource {
        switch restore {
        case .looking: "Looking for a purchase on this Apple Account."
        case .none: "There's no Kesta Pro on this Apple Account."
        case .unreachable: "Couldn't reach the App Store. Try again in a moment."
        case .idle:
            switch environment.access.freeSessionsLeft {
            case 0?: "You've used your free sessions."
            case 1?: "You have 1 free session left."
            case let left?: "You have \(left) free sessions left."
            case nil: "Everything in Kesta."
            }
        }
    }

    private func restorePurchases() {
        restore = .looking
        Task {
            switch await environment.purchases.restore() {
            case true?: restore = .idle
            case false?: restore = .none
            case nil: restore = .unreachable
            }
        }
    }
}
