import SwiftUI
import TrainingKit

struct SettingsView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingStartOver = false
    @Environment(AppEnvironment.self) private var environment
    private var developer: Bindable<DeveloperSettings> { Bindable(environment.developerSettings) }

    var body: some View {
        NavigationStack {
            List {
                if let profile = store.snapshot?.profile, profile.health.hasFlag {
                    Section {
                        Toggle(isOn: clearanceBinding(for: profile)) {
                            Text("My doctor has cleared me for hard exercise")
                        }
                        .listRowBackground(KestaColor.surface)
                    } header: {
                        Text("Health")
                    } footer: {
                        Text("Turning this on rebuilds your plan from today with interval sessions. Turning it off keeps every session at Steady or easier.")
                    }
                }

                if environment.health.isAvailable {
                    Section {
                        if environment.health.access == .notAsked {
                            Button("Connect Apple Health") {
                                Task { await environment.health.requestAccess() }
                            }
                            .listRowBackground(KestaColor.surface)
                        } else {
                            LabeledContent("Apple Health", value: environment.health.canSaveWorkouts ? String(localized: "Saving workouts") : String(localized: "Not saving workouts"))
                                .listRowBackground(KestaColor.surface)
                        }
                    } header: {
                        Text("Heart rate")
                    } footer: {
                        Text("Live heart rate from your Apple Watch or AirPods, and your sessions saved as workouts. To change what Kesta can read or save, open the Health app.")
                    }
                }

                Section {
                    Toggle("Simulated heart rate", isOn: developer.simulatedHeartRate)
                        .listRowBackground(KestaColor.surface)
                    if environment.developerSettings.simulatedHeartRate {
                        Toggle("Runs high from the second rep", isOn: developer.demoHeartRunsHigh)
                            .listRowBackground(KestaColor.surface)
                    }
                } header: {
                    Text("Demo")
                } footer: {
                    Text("For demos without a Watch. Simulated heart rate is marked demo, never saved to Apple Health, and never changes your plan.")
                }

                Section("About") {
                    Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .listRowBackground(KestaColor.surface)
                }

                Section {
                    Button("Start over", role: .destructive) { confirmingStartOver = true }
                        .listRowBackground(KestaColor.surface)
                } footer: {
                    Text("Go through the questions again and get a new plan.")
                }

                #if DEBUG
                Section("Developer") {
                    Picker("Session speed", selection: developer.sessionSpeed) {
                        Text("1×").tag(1.0)
                        Text("10×").tag(10.0)
                        Text("30×").tag(30.0)
                    }
                    .listRowBackground(KestaColor.surface)
                    NavigationLink("System check") {
                        SystemCheckView(model: systemCheck)
                    }
                    .listRowBackground(KestaColor.surface)
                }
                #endif
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(KestaColor.ground)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .tint(KestaColor.ink)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Start over?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
                Button("Start over", role: .destructive) {
                    dismiss()
                    store.reset()
                }
            } message: {
                Text("Your plan and finished sessions are removed from this iPhone and your account.")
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
