import AuthenticationServices
import SwiftUI
import TrainingKit

/// Settings as plain rows: a label on the left, a mono value on the right, grouped under
/// lowercase mono labels.
struct SettingsView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.authorizationController) private var authorizationController
    @State private var planningNext = false
    @State private var confirmingDelete = false
    @State private var deletion: Deletion = .idle
    @State private var showingPrivacy = false
    @Environment(AppEnvironment.self) private var environment
    private var developer: Bindable<DeveloperSettings> { Bindable(environment.developerSettings) }
    private var preferences: Bindable<Preferences> { Bindable(environment.preferences) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                    ProSettingsSection(environment: environment)

                    SettingsGroup("audio") {
                        ForEach(Array(AudioGuidance.allCases.enumerated()), id: \.element) { index, option in
                            if index > 0 { Hairline() }
                            AudioOptionRow(option: option, isSelected: environment.preferences.audio == option) {
                                environment.preferences.audio = option
                            }
                        }
                    }

                    SettingsGroup("heart rate", footer: "A nudge when you drift out of range.") {
                        ToggleRow(title: "Heart-rate alerts", isOn: preferences.heartRateAlerts)
                    }

                    SettingsGroup("coaching", footer: "On sends your goal, plan, training and fitness results, and what you write or say to Kai, to Google Gemini. Never your name, location or body details. Off, Kai coaches from this iPhone, with shorter answers.") {
                        ToggleRow(title: "Cloud coaching", isOn: Binding {
                            environment.preferences.cloudCoaching == true
                        } set: { allowed in
                            environment.answerCloudCoaching(allowed, from: .settings)
                        })
                    }

                    if environment.health.isAvailable {
                        SettingsGroup("apple health", footer: healthFooter) {
                            if environment.health.access == .notAsked {
                                HStack(alignment: .center) {
                                    VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                                        Text("Apple Health")
                                            .font(.body)
                                            .foregroundStyle(KestaColor.ink)
                                        Text("not connected")
                                            .font(.numeral(.subheadline))
                                            .foregroundStyle(KestaColor.inkMuted)
                                    }
                                    Spacer(minLength: Spacing.small)
                                    Button("Connect") {
                                        Task { await environment.health.requestAccess() }
                                    }
                                    .buttonStyle(CompactButtonStyle())
                                    .accessibilityLabel(Text("Connect Apple Health"))
                                }
                                .padding(.vertical, Spacing.medium)
                            } else {
                                // Health never tells an app what it may read, so Kesta doesn't claim to know.
                                ValueRow(title: "Reading", value: "managed in Health")
                                Hairline()
                                ValueRow(title: "Workouts", value: environment.health.canSaveWorkouts ? "saving" : "not saving")
                            }
                        }
                    }

                    GlassesSettingsSection(lens: environment.lens)

                    ReminderSettingsSection(environment: environment)

                    AccountSettingsSection(environment: environment)

                    UsageSharingSection(environment: environment)

                    if store.hasPlan {
                        SettingsGroup("you", footer: "Your health answers, birth year, height, weight and heart rates.") {
                            NavigationLink {
                                HealthAndBodyView(store: store)
                            } label: {
                                ChevronRow(title: "Health and body")
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    #if DEBUG
                    SettingsGroup("demo", footer: "Marked demo, never saved to Health.") {
                        ToggleRow(title: "Simulated heart rate", isOn: developer.simulatedHeartRate)
                        if environment.developerSettings.simulatedHeartRate {
                            Hairline()
                            ToggleRow(title: "Runs high from the second rep", isOn: developer.demoHeartRunsHigh)
                        }
                    }
                    #endif

                    SettingsGroup("plan", footer: "You see the new plan before it replaces this one. Your history and records stay.") {
                        ActionRow(title: "Start a new plan") { planningNext = true }
                    }

                    SettingsGroup("your data", footer: deletion.footer) {
                        if deletion == .deleting {
                            HStack(spacing: Spacing.small) {
                                ProgressView()
                                Text("Deleting your data")
                                    .font(.body)
                                    .foregroundStyle(KestaColor.inkMuted)
                            }
                            .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        } else {
                            ActionRow(title: "Delete all data", destructive: true) { confirmingDelete = true }
                        }
                    }

                    SettingsGroup("about") {
                        Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, Spacing.medium)
                        Hairline()
                        Button {
                            showingPrivacy = true
                        } label: {
                            ChevronRow(title: "Privacy policy")
                        }
                        .buttonStyle(.plain)
                        if let terms = environment.remoteConfig.values.terms {
                            Hairline()
                            LinkRow(title: "Terms of use", url: terms)
                        }
                        if let support = environment.remoteConfig.values.support {
                            Hairline()
                            LinkRow(title: "Get help", url: support)
                        }
                        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                            Hairline()
                            ValueRow(title: "Version", value: "\(version)")
                        }
                    }

                    #if DEBUG
                    SettingsGroup("developer") {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Session speed")
                                .font(.body)
                                .foregroundStyle(KestaColor.ink)
                            Spacer(minLength: Spacing.small)
                            Picker("Session speed", selection: developer.sessionSpeed) {
                                Text(verbatim: "1×").tag(1.0)
                                Text(verbatim: "10×").tag(10.0)
                                Text(verbatim: "30×").tag(30.0)
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .font(.numeral(.body))
                        }
                        .frame(minHeight: HitTarget.standard)
                        Hairline()
                        NavigationLink {
                            SystemCheckView(model: systemCheck)
                        } label: {
                            ChevronRow(title: "System check")
                        }
                        .buttonStyle(.plain)
                    }
                    #endif
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .tint(KestaColor.ink)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(deletion == .deleting)
                }
            }
            .sheet(isPresented: $planningNext) {
                NextBlockReview(store: store, coach: environment.coach)
            }
            .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete all data", role: .destructive, action: deleteEverything)
                Button("Keep my data", role: .cancel) {}
            } message: {
                Text("Your plan, sessions, fitness tests, records, built workouts and linked glasses go from this iPhone and your account. This can't be undone. Workouts saved to Apple Health stay there. A Kesta Pro subscription isn't cancelled by this: do that in your Apple Account.")
            }
            .interactiveDismissDisabled(deletion == .deleting)
            .sheet(isPresented: $showingPrivacy) {
                PrivacyPolicyView()
            }
        }
        .presentationBackground(KestaColor.ground)
    }

    /// Where Delete all data stands, said under the row.
    private enum Deletion: Equatable {
        case idle
        case deleting
        case failed(AppEnvironment.DeletionError)

        var footer: LocalizedStringResource {
            switch self {
            case .idle, .deleting: "Here and in your account. Can't be undone."
            case .failed(.needsAppleSignIn): "Your account is linked to Apple, so deleting it needs you to sign in with Apple once more."
            case .failed(.offline): "You're offline. Deleting needs a connection, so nothing is left behind. Try again when you're back online."
            case .failed(.incomplete): "Some of your data couldn't be deleted. Try again."
            }
        }
    }

    private func deleteEverything() {
        deletion = .deleting
        Task {
            do throws(AppEnvironment.DeletionError) {
                try await environment.deleteEverything(appleAuthorization: await appleConfirmation())
                deletion = .idle
                dismiss()
            } catch {
                deletion = .failed(error)
            }
        }
    }

    /// Apple asks for a fresh sign-in before an account linked to it can be deleted, so Kesta can
    /// also be removed from the Apple Account. `nil` when it isn't linked, or was cancelled.
    private func appleConfirmation() async -> AppleAuthorization? {
        guard environment.account.isLinkedToApple else { return nil }
        let nonce = AppleNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = []
        request.nonce = nonce.hashed
        guard let result = try? await authorizationController.performRequest(request),
              case .appleID(let credential) = result else { return nil }
        return AppleAuthorization(credential, nonce: nonce)
    }

    /// What Health gives, and where what Kesta reads is changed: only the Health app can.
    private var healthFooter: LocalizedStringResource {
        environment.health.access == .notAsked
            ? "Live heart rate from heart-rate AirPods or a Bluetooth strap, and your VO2 max."
            : "Change what Kesta can read or save in the Health app: your picture, then Apps, then Kesta."
    }
}

// MARK: - Rows

/// A group of rows under a lowercase mono label, with an optional note below.
struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringResource
    var footer: LocalizedStringResource?
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringResource, footer: LocalizedStringResource? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            GroupLabel(title)
            VStack(spacing: 0) {
                Hairline()
                content
                Hairline()
            }
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.xSmall)
            }
        }
    }
}

/// A label with a mono value on the right; stacked at accessibility sizes.
struct ValueRow: View {
    let title: LocalizedStringResource
    let value: LocalizedStringResource
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        AdaptiveRow(stacked: dynamicTypeSize.isAccessibilitySize) {
            Text(title)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
            Text(value)
                .font(.numeral(.body))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ToggleRow: View {
    let title: LocalizedStringResource
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.kesta)
        .padding(.vertical, Spacing.small)
        .frame(minHeight: HitTarget.standard)
    }
}

/// A small outlined capsule for an action inside a row.
private struct CompactButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(KestaColor.ground)
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: HitTarget.standard)
            .background(KestaColor.ink.opacity(configuration.isPressed ? 0.8 : 1), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

struct ActionRow: View {
    let title: LocalizedStringResource
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            Text(title)
                .font(.body)
                .foregroundStyle(destructive ? Color.red : KestaColor.ink)
                .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A row that opens a page outside Kesta.
struct LinkRow: View {
    let title: LocalizedStringResource
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack {
                Text(title)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: HitTarget.standard)
            .contentShape(.rect)
        }
    }
}

struct ChevronRow: View {
    let title: LocalizedStringResource

    var body: some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: HitTarget.standard)
        .contentShape(.rect)
    }
}

/// One audio option: its name, what it says, and a check when chosen.
private struct AudioOptionRow: View {
    let option: AudioGuidance
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(option.name)
                        .font(.body)
                        .foregroundStyle(KestaColor.ink)
                    Text(option.summary)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Spacing.small)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview("Rows") {
    VStack(alignment: .leading, spacing: Spacing.xxLarge) {
        SettingsGroup("audio") {
            AudioOptionRow(option: .off, isSelected: false) {}
            Hairline()
            AudioOptionRow(option: .guided, isSelected: true) {}
        }
        SettingsGroup("apple health", footer: "Open the Health app to change what Kesta can read.") {
            ValueRow(title: "Reading", value: "managed in Health")
            Hairline()
            ToggleRow(title: "Heart-rate alerts", isOn: .constant(true))
        }
    }
    .padding()
    .background(KestaColor.ground)
}
