import ProductKit
import SwiftUI
import TrainingKit

typealias AnalyticsPlace = AnalyticsEvent.Place

/// Settings → Your training: whether it's backed up, and linking it to an Apple Account so it
/// comes back on a new iPhone.
struct AccountSettingsSection: View {
    let environment: AppEnvironment
    @State private var link: AppleLinkModel

    init(environment: AppEnvironment) {
        self.environment = environment
        _link = State(initialValue: AppleLinkModel(environment: environment, place: .settings))
    }

    var body: some View {
        SettingsGroup("backup", footer: footer) {
            ValueRow(title: "Your training", value: status)
            if environment.planSync.backupStatus == .failed {
                Hairline()
                ActionRow(title: "Try again") { Task { await environment.resume() } }
            }
            Hairline()
            if environment.account.isLinkedToApple {
                ValueRow(title: "Apple Account", value: "linked")
            } else {
                AppleSignInButton(onResult: link.connect)
                    .disabled(link.isWorking)
                    .opacity(link.isWorking ? 0.5 : 1)
                    .padding(.vertical, Spacing.medium)
            }
        }
        .joinQuestion(link)
    }

    private var status: LocalizedStringResource {
        switch environment.planSync.backupStatus {
        case .upToDate: "backed up"
        case .waitingForNetwork: "waiting for a connection"
        case .failed: "not backed up"
        case .needsUpdate: "update Kesta to back up"
        }
    }

    private var footer: LocalizedStringResource {
        if case .failed(let message) = link.state { return message }
        if link.isWorking { return "Linking your training." }
        return environment.account.isLinkedToApple
            ? "Sign in with the same Apple Account on a new iPhone and it's all there."
            : "Link your Apple Account so your training comes back on a new iPhone. Kesta doesn't see your name or email."
    }
}

/// On Today, once there's something worth keeping: the offer to link an Apple Account.
struct KeepProgressCard: View {
    let environment: AppEnvironment
    @State private var link: AppleLinkModel

    init(environment: AppEnvironment) {
        self.environment = environment
        _link = State(initialValue: AppleLinkModel(environment: environment, place: .today))
    }

    /// After the first finished session, until it's linked or put away.
    static func isOffered(in environment: AppEnvironment) -> Bool {
        !environment.preferences.dismissedAccountOffer
            && !environment.account.isLinkedToApple
            && environment.account.uid != nil
            && !(environment.training.snapshot?.sessions.isEmpty ?? true)
    }

    var body: some View {
        OfferCard(title: "Keep your training safe", detail: detail) {
            AppleSignInButton(onResult: link.connect)
                .disabled(link.isWorking)
                .opacity(link.isWorking ? 0.5 : 1)
        } onDismiss: {
            environment.preferences.dismissedAccountOffer = true
        }
        .joinQuestion(link)
    }

    private var detail: LocalizedStringResource {
        if case .failed(let message) = link.state { return message }
        return "For now it can't move to a new iPhone. Link your Apple Account and it comes back there. Kesta doesn't see your name or email."
    }
}

/// A quiet offer on Today: what it's for, one way to take it, one way to put it away for good.
struct OfferCard<Action: View>: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    @ViewBuilder let action: Action
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(KestaColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Spacing.small)
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(KestaColor.inkMuted)
                            .frame(width: HitTarget.standard, height: HitTarget.standard)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Not now"))
                    // The whole target, without making the title's line any taller.
                    .padding(-Spacing.medium)
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            action
        }
        .card()
    }

    private func dismiss() {
        withAnimation(.kestaFade, onDismiss)
    }
}

/// Onboarding on a new iPhone: bring back training that's already in an Apple Account.
struct RestoreAccountView: View {
    let environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var state: Progress = .ready

    private enum Progress: Equatable {
        case ready, working, nothingFound
        case failed(LocalizedStringResource)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text("Welcome back")
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.body)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if state == .nothingFound {
                Button("Build a plan") { dismiss() }
                    .buttonStyle(.primary)
            } else if state == .working {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .accessibilityLabel(Text("Looking for your training"))
            } else {
                AppleSignInButton(label: .signIn, onResult: restore)
            }
            Button("Not now") { dismiss() }
                .buttonStyle(.secondary)
                .disabled(state == .working)
        }
        .padding(Spacing.page)
        .padding(.top, Spacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .presentationBackground(KestaColor.ground)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(state == .working)
        // The plan arrived: the main app takes over from onboarding.
        .onChange(of: environment.training.hasPlan) { _, hasPlan in
            if hasPlan { dismiss() }
        }
    }

    private var detail: LocalizedStringResource {
        switch state {
        case .ready: "Sign in with the Apple Account you linked before, and your plan, sessions and fitness come back."
        case .working: "Looking for your training."
        case .nothingFound: "There's no training linked to this Apple Account yet. It's linked now, so what you do from here is safe."
        case .failed(let message): message
        }
    }

    private func restore(_ authorization: AppleAuthorization?) {
        guard let authorization else {
            state = .failed("Apple couldn't sign you in. Try again.")
            return
        }
        state = .working
        Task {
            do {
                let found = try await environment.restoreFromApple(idToken: authorization.idToken, rawNonce: authorization.rawNonce)
                environment.analytics.track(.accountLinked(place: .onboarding, joinedExisting: found))
                if !found { state = .nothingFound }
            } catch {
                environment.analytics.track(.accountLinkFailed(place: .onboarding))
                state = switch error {
                case .cancelled: .ready
                case .offline: .failed("You're offline. Try again when you're back online.")
                case .unavailable, .failed: .failed("That didn't work, and nothing changed. Try again, or build a new plan.")
                }
            }
        }
    }
}
