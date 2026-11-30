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
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        GroupLabel("yours")
                        if library.isEmpty {
                            NavigationLink(value: WorkoutLink(workout: blank, isSaved: false)) {
                                BuildYourOwn()
                            }
                            .buttonStyle(PressableStyle())
                        } else {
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
                                Hairline()
                                NavigationLink(value: WorkoutLink(workout: blank, isSaved: false)) {
                                    NewWorkoutRow()
                                }
                                .buttonStyle(.plain)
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
            }
            .tint(KestaColor.ink)
        }
        .presentationBackground(KestaColor.ground)
        // The list is short: the sheet rises as far as it needs, and pulls up for the builder.
        .presentationDetents([.fraction(0.72), .large])
    }

    /// The machine a new workout starts on: one of the athlete's, preferring one that suits
    /// intervals.
    private var machine: CardioMode {
        let modes = store.snapshot?.profile.modes ?? []
        let order: [CardioMode] = [.indoorBike, .rower, .treadmill, .outdoorRun, .skiErg, .airBike, .elliptical, .outdoorRide, .walkHike, .swim]
        return order.first { modes.contains($0) } ?? .indoorBike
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

/// The empty "yours" section: one clear way to build a workout, with its shape to come.
private struct BuildYourOwn: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .bottom, spacing: Spacing.xSmall) {
                ForEach(Array([0.3, 0.45, 0.8, 0.45, 0.8, 0.45, 0.8, 0.3].enumerated()), id: \.offset) { _, height in
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .strokeBorder(KestaColor.inkFaint, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(height: 40 * height)
                }
            }
            .frame(height: 40, alignment: .bottom)
            .accessibilityHidden(true)
            HStack(spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text("Build your own")
                        .font(.headline)
                        .foregroundStyle(KestaColor.ink)
                    Text("Set the reps, the effort and the rest. Save it to run again.")
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Spacing.small)
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(KestaColor.ground)
                    .frame(width: 36, height: 36)
                    .background(KestaColor.ink, in: .circle)
                    .accessibilityHidden(true)
            }
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
        .contentShape(.rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The last row under the athlete's own workouts: build another.
private struct NewWorkoutRow: View {
    var body: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: "plus")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .frame(width: Spacing.xLarge)
                .accessibilityHidden(true)
            Text("New workout")
                .font(.body.weight(.medium))
                .foregroundStyle(KestaColor.ink)
            Spacer()
        }
        .padding(.vertical, Spacing.medium)
        .frame(minHeight: HitTarget.standard)
        .contentShape(.rect)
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
