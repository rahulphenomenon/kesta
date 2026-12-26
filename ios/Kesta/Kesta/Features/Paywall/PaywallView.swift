import ProductKit
import StoreKit
import SwiftUI
import TrainingKit

/// Kesta Pro: what it is, what it costs, and one button. Prices come from the App Store, the
/// words from what the athlete was doing when it opened.
struct PaywallView: View {
    let trigger: AnalyticsEvent.PaywallTrigger
    let purchases: PurchaseService
    let reminders: ReminderService
    /// Drawn at the top: the athlete's own next session, never a stock picture.
    var structure: SessionStructure?
    /// Free sessions still to use, when there are any.
    var freeSessionsLeft: Int?
    var terms: URL?
    let track: (AnalyticsEvent) -> Void
    /// Runs once Kesta Pro is on and this has closed.
    var onPurchased: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var chosen: String?
    @State private var message: LocalizedStringResource?
    @State private var showingPrivacy = false
    @State private var hasBought = false
    @State private var isRestoring = false

    var body: some View {
        NavigationStack {
            Group {
                if hasBought {
                    PurchaseDoneView(membership: purchases.membership, reminders: reminders) { dismiss() }
                } else {
                    offer
                }
            }
            .background(KestaColor.ground)
            .toolbar {
                if !hasBought {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                            .disabled(purchases.isBusy)
                    }
                }
            }
            .tint(KestaColor.ink)
        }
        .presentationBackground(KestaColor.ground)
        .interactiveDismissDisabled(purchases.isBusy)
        .sheet(isPresented: $showingPrivacy) { PrivacyPolicyView() }
        .task {
            track(.paywallShown(trigger))
            await load()
        }
        .onDisappear {
            track(.paywallClosed(trigger, purchased: hasBought))
            if hasBought { onPurchased() }
        }
        // Bought or restored elsewhere, on another device or in Settings, while this was up.
        .onChange(of: purchases.status) { _, status in
            if status == .pro { finish() }
        }
        .sensoryFeedback(.success, trigger: hasBought)
    }

    // MARK: - The offer

    private var offer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                if let structure {
                    StructureStrip(structure: structure)
                        .frame(height: ShapeSize.card)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(title)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(reason)
                        .font(.body)
                        .foregroundStyle(KestaColor.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    Hairline()
                    IncludedRow(title: "Every session, coached", detail: "Cues in your ear, and reps that ease off when your heart rate says so.")
                    Hairline()
                    IncludedRow(title: "A plan that moves with you", detail: "Each session you finish shapes the next one.")
                    Hairline()
                    IncludedRow(title: "Kai, whenever you need it", detail: "Ask anything about your training, or say what changed.")
                    Hairline()
                }

                plans
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.xLarge)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) { action }
    }

    @ViewBuilder private var plans: some View {
        switch purchases.offer {
        case .idle, .loading:
            HStack(spacing: Spacing.small) {
                ProgressView()
                Text("Getting prices from the App Store")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .accessibilityElement(children: .combine)
        case .unavailable:
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("The App Store isn't answering right now, so there are no prices to show. Nothing has been charged.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await load() } }
                    .buttonStyle(.secondary)
            }
            .card()
        case .ready(let options):
            VStack(spacing: Spacing.small) {
                ForEach(options) { option in
                    PlanOptionRow(option: option, isChosen: option.id == selected?.id) {
                        chosen = option.id
                        message = nil
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: chosen)
        }
    }

    private var action: some View {
        VStack(spacing: Spacing.small) {
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            if let selected {
                Text(selected.terms)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    buy(selected)
                } label: {
                    if purchases.isBusy {
                        ProgressView()
                            .tint(KestaColor.ink)
                            .accessibilityLabel(Text("Waiting for the App Store"))
                    } else {
                        Text(selected.callToAction)
                    }
                }
                .buttonStyle(.primary)
                .disabled(purchases.isBusy || isRestoring)
            }
            if let freeSessionsLeft, freeSessionsLeft > 0 {
                Button { dismiss() } label: {
                    Text("Not now, use my free sessions")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KestaColor.ink)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(purchases.isBusy)
            }
            footer
        }
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
        .animation(.kestaFade, value: message)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.large) { links }
            VStack(spacing: 0) { links }
        }
        .font(.footnote)
        .foregroundStyle(KestaColor.inkMuted)
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var links: some View {
        Button(action: restore) {
            Text(isRestoring ? "Looking" : "Restore purchases").footerTarget()
        }
        .disabled(purchases.isBusy || isRestoring)
        if let terms {
            Button { openURL(terms) } label: { Text("Terms").footerTarget() }
                .accessibilityAddTraits(.isLink)
        }
        Button { showingPrivacy = true } label: { Text("Privacy").footerTarget() }
    }

    // MARK: - Words

    private var title: LocalizedStringResource {
        switch trigger {
        case .onboarding: "Your plan is ready"
        case .session, .coach, .newPlan: "Keep going with Kesta Pro"
        case .settings: "Kesta Pro"
        }
    }

    private var reason: LocalizedStringResource {
        switch trigger {
        case .onboarding:
            if let freeSessionsLeft, freeSessionsLeft > 0 {
                "Your first \(freeSessionsLeft) sessions are free, with everything in Kesta. After that, Kesta Pro keeps you going."
            } else {
                "Kesta Pro coaches you through every session of it."
            }
        case .session:
            "You've used your free sessions. Your plan, history and progress stay yours either way."
        case .coach:
            "You've used your free sessions, and Kai comes with Kesta Pro. You can still move your sessions around yourself in Plan."
        case .newPlan:
            "You've used your free sessions, and new plans come with Kesta Pro. Your history and progress stay yours either way."
        case .settings:
            "Everything in Kesta, for as long as you train."
        }
    }

    // MARK: - Doing

    private var selected: PurchaseService.PlanOption? {
        guard case .ready(let options) = purchases.offer else { return nil }
        return options.first { $0.id == chosen } ?? options.first
    }

    private func load() async {
        await purchases.loadOffer()
        if purchases.offer == .unavailable { track(.paywallUnavailable(trigger)) }
    }

    private func buy(_ option: PurchaseService.PlanOption) {
        message = nil
        Task {
            switch await purchases.purchase(option) {
            case .purchased: finish()
            case .cancelled: break
            case .pending: message = "Waiting for approval. Kesta Pro turns on as soon as it's given."
            case .failed(let reason): message = Self.explanation(for: reason)
            }
        }
    }

    private func restore() {
        message = nil
        isRestoring = true
        Task {
            defer { isRestoring = false }
            switch await purchases.restore() {
            case true?: finish()
            case false?: message = "There's no Kesta Pro on this Apple Account."
            case nil: message = "Couldn't reach the App Store. Try again in a moment."
            }
        }
    }

    private func finish() {
        guard !hasBought else { return }
        withAnimation(.kestaFade) { hasBought = true }
    }

    private static func explanation(for failure: AnalyticsEvent.PurchaseFailure) -> LocalizedStringResource {
        switch failure {
        case .offline: "You're offline. Nothing was charged. Try again when you're back online."
        case .notAllowed: "Purchases are turned off on this iPhone, in Screen Time or by whoever manages it."
        case .unavailable: "This plan isn't available right now. Nothing was charged."
        case .store: "The App Store couldn't finish the purchase. If you were charged, tap Restore purchases."
        case .otherAccount: "This Apple Account's subscription belongs to another Kesta account. Sign in to that one in Settings."
        case .unknown: "Something went wrong. If you were charged, tap Restore purchases."
        }
    }
}

private extension View {
    /// A small link with a full-size touch target.
    func footerTarget() -> some View {
        frame(minHeight: HitTarget.standard).contentShape(.rect)
    }
}

/// One thing that comes with Kesta Pro.
private struct IncludedRow: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(KestaColor.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }
}

/// One plan: its price large, as charged, and what it works out to beside it.
private struct PlanOptionRow: View {
    let option: PurchaseService.PlanOption
    let isChosen: Bool
    let choose: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: choose) {
            AdaptiveRow(stacked: dynamicTypeSize.isAccessibilitySize) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(option.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(KestaColor.ink)
                    if let note {
                        Text(note)
                            .font(.unit)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
                VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: Spacing.xxSmall) {
                    Text(option.price)
                        .font(.numeral(.title3))
                        .foregroundStyle(KestaColor.ink)
                    Text(option.period == .annual ? "a year" : "a month")
                        .font(.unit)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, minHeight: HitTarget.session, alignment: .leading)
            .background(isChosen ? KestaColor.raised : KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(isChosen ? KestaColor.ink : KestaColor.hairline, lineWidth: isChosen ? 1.5 : 1)
            }
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }

    private var note: LocalizedStringResource? {
        switch (option.monthlyEquivalent, option.saving) {
        case (let monthly?, let saving?): "\(monthly) a month, \(saving)% less"
        case (let monthly?, nil): "\(monthly) a month"
        default: nil
        }
    }
}

extension PurchaseService.PlanOption {
    var name: LocalizedStringResource {
        switch period {
        case .annual: "Yearly"
        case .monthly: "Monthly"
        }
    }

    /// The whole deal in a sentence, by the button that agrees to it.
    var terms: LocalizedStringResource {
        switch (trial, period) {
        case (let trial?, .annual): "\(trial.words) free, then \(price) a year. Renews until you cancel."
        case (let trial?, .monthly): "\(trial.words) free, then \(price) a month. Renews until you cancel."
        case (nil, .annual): "\(price) a year. Renews until you cancel."
        case (nil, .monthly): "\(price) a month. Renews until you cancel."
        }
    }

    var callToAction: LocalizedStringResource {
        if let trial { "Try it free for \(trial.words)" } else { "Get Kesta Pro" }
    }
}

extension TrialLength {
    /// "7 days", "1 month". Weeks are said in days, which is how people count them.
    var words: String {
        switch unit {
        case .day, .week: String(localized: "\(days ?? value) days")
        case .month: value == 1 ? String(localized: "1 month") : String(localized: "\(value) months")
        case .year: value == 1 ? String(localized: "1 year") : String(localized: "\(value) years")
        }
    }
}

/// Kesta Pro is on. A trial also offers a reminder before it turns into a paid plan.
private struct PurchaseDoneView: View {
    let membership: PurchaseService.Membership?
    let reminders: ReminderService
    let close: () -> Void
    @State private var reminder: Reminder = .offered

    private enum Reminder { case offered, on, refused }

    private var trialEnd: Date? {
        guard let membership, membership.isTrial, membership.willRenew, let until = membership.until,
              reminders.canRemindBeforeTrialEnds(until) else { return nil }
        return until
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Spacer()
            Text("Kesta Pro is on")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.body)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if trialEnd != nil {
                switch reminder {
                case .offered:
                    Button("Remind me before it ends", action: remind)
                        .buttonStyle(.secondary)
                case .on:
                    note("Kesta will remind you before it ends.")
                case .refused:
                    note("Notifications are off for Kesta, so there won't be a reminder. You can turn them on in the Settings app.")
                }
            }
            Button("Back to training", action: close)
                .buttonStyle(.primary)
        }
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var detail: LocalizedStringResource {
        if let membership, membership.isTrial, let until = membership.until {
            "Your trial is free until \(until.formatted(.dateTime.weekday(.wide).day().month(.wide))). You can cancel any time in your Apple Account."
        } else {
            "Thank you for backing your training, and Kesta. Every session is open."
        }
    }

    private func note(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(KestaColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func remind() {
        guard let trialEnd else { return }
        Task {
            if await reminders.requestPermission() {
                await reminders.remindBeforeTrialEnds(trialEnd)
                reminder = .on
            } else {
                reminder = .refused
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
private struct PaywallPreview: View {
    let trigger: AnalyticsEvent.PaywallTrigger
    let offer: PurchaseService.Offer
    var left: Int?
    @State private var purchases = PurchaseService(apiKey: nil, analytics: NoAnalytics(), sharesUsage: false)

    var body: some View {
        PaywallView(trigger: trigger, purchases: purchases, reminders: ReminderService(preferences: Preferences()), structure: SessionBuilder.norwegian4x4(reps: 4), freeSessionsLeft: left, terms: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"), track: { _ in })
            // After the view's own load, which finds no store in a preview.
            .task {
                try? await Task.sleep(for: .milliseconds(50))
                purchases.show(status: .free, offer: offer)
            }
    }

    static let options: PurchaseService.Offer = .ready([
        .init(id: "annual", period: .annual, price: "$59.99", monthlyEquivalent: "$5.00", saving: 49, trial: TrialLength(value: 1, unit: .week)),
        .init(id: "monthly", period: .monthly, price: "$9.99"),
    ])
}

#Preview("After onboarding") {
    PaywallPreview(trigger: .onboarding, offer: PaywallPreview.options, left: 3)
}

#Preview("Free sessions used") {
    PaywallPreview(trigger: .session, offer: PaywallPreview.options)
}

#Preview("No prices, AX3") {
    PaywallPreview(trigger: .session, offer: .unavailable)
        .dynamicTypeSize(.accessibility3)
}
#endif
