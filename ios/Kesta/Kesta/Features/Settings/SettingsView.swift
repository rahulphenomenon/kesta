import SwiftUI
import TrainingKit

/// Settings as plain rows: a label on the left, a mono value on the right, grouped under
/// lowercase mono labels.
struct SettingsView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingStartOver = false
    @State private var confirmingDelete = false
    @State private var deletion: Deletion = .idle
    @Environment(AppEnvironment.self) private var environment
    private var developer: Bindable<DeveloperSettings> { Bindable(environment.developerSettings) }
    private var preferences: Bindable<Preferences> { Bindable(environment.preferences) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                    SettingsGroup("audio") {
                        ForEach(Array(AudioGuidance.allCases.enumerated()), id: \.element) { index, option in
                            if index > 0 { Hairline() }
                            AudioOptionRow(option: option, isSelected: environment.preferences.audio == option) {
                                environment.preferences.audio = option
                            }
                        }
                    }

                    SettingsGroup("heart rate", footer: "When your heart rate stays out of the step's range, Kesta says so and shows it, at most once a minute.") {
                        ToggleRow(title: "Heart-rate alerts", isOn: preferences.heartRateAlerts)
                    }

                    SettingsGroup("coaching", footer: "On: your answers, plan, session summaries and spoken lines go to Google's Gemini through Firebase, for richer plans and a natural voice. Off: everything stays on this iPhone. The training rules decide every number either way.") {
                        ToggleRow(title: "Cloud coaching", isOn: Binding {
                            environment.preferences.cloudCoaching == true
                        } set: { allowed in
                            environment.preferences.cloudCoaching = allowed
                        })
                    }

                    if environment.health.isAvailable {
                        SettingsGroup("apple health", footer: "Live heart rate comes from heart-rate AirPods or a Bluetooth chest strap, through Apple Health. Kesta saves each session as a workout. To change what Kesta can read or save, open the Health app.") {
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
                                ValueRow(title: "Apple Health", value: "connected")
                                Hairline()
                                ValueRow(title: "Workouts", value: environment.health.canSaveWorkouts ? "saving" : "not saving")
                            }
                        }
                    }

                    GlassesSettingsSection(lens: environment.lens)

                    if let profile = store.snapshot?.profile, profile.health.hasFlag {
                        SettingsGroup("health", footer: "On, your plan adds interval sessions from today. Off, every session stays at Steady or easier. Finished sessions stay as they are.") {
                            ToggleRow(title: "My doctor has cleared me for hard exercise", isOn: clearanceBinding(for: profile))
                        }
                    }

                    SettingsGroup("demo", footer: "For demos without a heart-rate sensor. Simulated heart rate is marked demo, never saved to Apple Health, and never changes your plan.") {
                        ToggleRow(title: "Simulated heart rate", isOn: developer.simulatedHeartRate)
                        if environment.developerSettings.simulatedHeartRate {
                            Hairline()
                            ToggleRow(title: "Runs high from the second rep", isOn: developer.demoHeartRunsHigh)
                        }
                    }

                    SettingsGroup("about") {
                        Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, Spacing.medium)
                        if let privacy = environment.remoteConfig.values.privacyPolicy {
                            Hairline()
                            Link(destination: privacy) {
                                ChevronRow(title: "Privacy policy")
                            }
                            .buttonStyle(.plain)
                        }
                        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                            Hairline()
                            ValueRow(title: "Version", value: "\(version)")
                        }
                    }

                    SettingsGroup("plan", footer: "Answer the questions again for a new plan. Your history and records stay.") {
                        ActionRow(title: "Start a new plan", destructive: true) { confirmingStartOver = true }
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
            .confirmationDialog("Start a new plan?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
                Button("Start a new plan", role: .destructive) {
                    dismiss()
                    store.reset()
                }
                Button("Keep my plan", role: .cancel) {}
            } message: {
                Text("You'll build a new plan from a few questions. Finished sessions, fitness tests and records stay.")
            }
            .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete all data", role: .destructive, action: deleteEverything)
                Button("Keep my data", role: .cancel) {}
            } message: {
                Text("Your plan, sessions, fitness tests, records, built workouts and linked glasses go from this iPhone and your account. This can't be undone. Workouts saved to Apple Health stay there.")
            }
            .interactiveDismissDisabled(deletion == .deleting)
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
            case .idle, .deleting: "Removes everything Kesta keeps about you, here and in your account."
            case .failed(.offline): "You're offline. Deleting needs a connection, so nothing is left behind. Try again when you're back online."
            case .failed(.incomplete): "Some of your data couldn't be deleted. Try again."
            }
        }
    }

    private func deleteEverything() {
        deletion = .deleting
        Task {
            do throws(AppEnvironment.DeletionError) {
                try await environment.deleteEverything()
                deletion = .idle
                dismiss()
            } catch {
                deletion = .failed(error)
            }
        }
    }

    private func clearanceBinding(for profile: AthleteProfile) -> Binding<Bool> {
        Binding {
            profile.health.clearedByDoctor
        } set: { cleared in
            var updated = profile
            updated.health.clearedByDoctor = cleared
            store.replan(with: updated)
        }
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

private struct ToggleRow: View {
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
                .foregroundStyle(KestaColor.ink)
                .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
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
            ValueRow(title: "Apple Health", value: "connected")
            Hairline()
            ToggleRow(title: "Heart-rate alerts", isOn: .constant(true))
        }
    }
    .padding()
    .background(KestaColor.ground)
}
