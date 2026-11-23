import SwiftUI
import TrainingKit

struct SettingsView: View {
    let store: TrainingStore
    let systemCheck: SystemCheckModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingStartOver = false

    var body: some View {
        NavigationStack {
            List {
                if let profile = store.snapshot?.profile, profile.health.hasFlag {
                    Section {
                        Toggle(isOn: clearanceBinding(for: profile)) {
                            Text("My doctor has cleared me for hard exercise")
                        }
                        .listRowBackground(KestaColor.panel)
                    } header: {
                        Text("Health")
                    } footer: {
                        Text("Turning this on rebuilds your plan from today with interval sessions. Turning it off keeps every session at Steady or easier.")
                    }
                }

                Section("About") {
                    Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .listRowBackground(KestaColor.panel)
                }

                Section {
                    Button("Start over", role: .destructive) { confirmingStartOver = true }
                        .listRowBackground(KestaColor.panel)
                } footer: {
                    Text("Go through the questions again and get a new plan.")
                }

                #if DEBUG
                Section("Developer") {
                    NavigationLink("System check") {
                        SystemCheckView(model: systemCheck)
                    }
                    .listRowBackground(KestaColor.panel)
                }
                #endif
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(KestaColor.ground)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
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
                Text("Your current plan will be replaced.")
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
