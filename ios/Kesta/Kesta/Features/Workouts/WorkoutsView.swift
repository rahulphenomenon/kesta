import SwiftUI
import TrainingKit

/// Workouts outside the plan: the athlete's own, and a few well-known sessions to start from.
/// Each opens in the builder, where it can run now, be saved, or go into the plan.
struct WorkoutsView: View {
    let store: TrainingStore
    /// Runs a workout now. The presenter closes this sheet first.
    let onStart: (PlannedSession) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                    Text("Your plan stays as it is. A workout done here counts toward your week and your records.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)

                    let library = store.snapshot?.library ?? []
                    if !library.isEmpty {
                        VStack(alignment: .leading, spacing: Spacing.xSmall) {
                            GroupLabel("yours")
                            VStack(spacing: 0) {
                                ForEach(Array(library.enumerated()), id: \.element.id) { index, workout in
                                    if index > 0 { Hairline() }
                                    NavigationLink(value: WorkoutLink(workout: workout, isSaved: true)) {
                                        WorkoutRow(workout: workout, profile: store.snapshot?.profile)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            store.deleteWorkout(workout.id)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        GroupLabel("start from")
                        VStack(spacing: 0) {
                            ForEach(Array(presets.enumerated()), id: \.element.name) { index, workout in
                                if index > 0 { Hairline() }
                                NavigationLink(value: WorkoutLink(workout: workout, isSaved: false)) {
                                    WorkoutRow(workout: workout, profile: store.snapshot?.profile)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .navigationTitle("Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: WorkoutLink.self) { link in
                WorkoutBuilderView(workout: link.workout, store: store, isSaved: link.isSaved, onStart: onStart)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: WorkoutLink(workout: blank, isSaved: false)) {
                        Label("New workout", systemImage: "plus")
                    }
                }
            }
            .tint(KestaColor.ink)
        }
        .presentationBackground(KestaColor.ground)
    }

    /// The machine a new workout starts on: one of the athlete's, preferring one that suits
    /// intervals.
    private var machine: CardioMode {
        let modes = store.snapshot?.profile.modes ?? []
        let order: [CardioMode] = [.indoorBike, .rower, .treadmill, .outdoorRun, .skiErg, .airBike, .elliptical, .outdoorRide, .walkHike, .swim]
        return order.first(where: modes.contains) ?? .indoorBike
    }

    private var blank: CustomWorkout {
        CustomWorkout(name: "", mode: machine, warmUpMinutes: 5, main: .continuous(minutes: 30, effort: .easy), coolDownMinutes: 5)
    }

    /// Well-known sessions, with the same parameters the plan uses (docs/TRAINING.md §2).
    private var presets: [CustomWorkout] {
        [
            CustomWorkout(name: String(localized: "Zone 2"), mode: machine, warmUpMinutes: 0, main: .continuous(minutes: 45, effort: .easy), coolDownMinutes: 0),
            CustomWorkout(name: String(localized: "Long easy"), mode: machine, warmUpMinutes: 0, main: .continuous(minutes: 75, effort: .easy), coolDownMinutes: 0),
            CustomWorkout(name: String(localized: "4 × 4 min"), mode: machine, warmUpMinutes: 10, main: .intervals(.init(reps: 4, workSeconds: 240, workEffort: .hard, recoverySeconds: 180)), coolDownMinutes: 5),
            CustomWorkout(name: String(localized: "Tempo 2 × 10 min"), mode: machine, warmUpMinutes: 10, main: .intervals(.init(reps: 2, workSeconds: 600, workEffort: .steady, recoverySeconds: 180)), coolDownMinutes: 5),
            CustomWorkout(name: String(localized: "30/30s"), mode: machine, warmUpMinutes: 10, main: .intervals(.init(reps: 10, workSeconds: 30, workEffort: .veryHard, recoverySeconds: 30, recoveryEffort: .recovery, sets: 2, setRestSeconds: 180)), coolDownMinutes: 5),
        ]
    }
}

/// Opens a workout in the builder.
struct WorkoutLink: Hashable {
    let workout: CustomWorkout
    let isSaved: Bool
}

/// A workout as a row: machine, name, shape and minutes, after the rules.
private struct WorkoutRow: View {
    let workout: CustomWorkout
    let profile: AthleteProfile?

    var body: some View {
        let structure = profile.map { TrainingRules.check(workout, for: $0, on: .now).structure } ?? SessionStructure([])
        HStack(spacing: Spacing.medium) {
            Image(systemName: workout.mode.symbol)
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .frame(width: Spacing.xLarge)
                .accessibilityHidden(true)
            Text(workout.name.isEmpty ? String(localized: SessionCopy.builtName(for: structure)) : workout.name)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Spacing.small)
            StructureStrip(structure: structure)
                .frame(width: ShapeSize.rowWidth, height: ShapeSize.row)
                .accessibilityHidden(true)
            Text("\(structure.totalMinutes)′")
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: Spacing.xxLarge, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.medium)
        .frame(minHeight: HitTarget.standard)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(workout.name.isEmpty ? String(localized: SessionCopy.builtName(for: structure)) : workout.name), \(String(localized: workout.mode.name)), \(structure.totalMinutes) minutes"))
    }
}

#Preview("Workouts") {
    WorkoutsView(store: TrainingStore(fileURL: URL.temporaryDirectory.appending(path: "preview-training.json")), onStart: { _ in })
}
