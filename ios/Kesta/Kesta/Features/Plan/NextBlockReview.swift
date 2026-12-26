import CoachKit
import ProductKit
import SwiftUI
import TrainingKit

/// The next block on one screen, built by the rules from what Kesta already knows: the profile,
/// and fitness as it is now. One tap starts it. The current plan stays until then, and finished
/// sessions, tests and records always do. Looking is always free; once the free sessions are
/// used, starting a new block needs Kesta Pro (docs/PRODUCT.md).
struct NextBlockReview: View {
    let store: TrainingStore
    let coach: any Coach
    @State private var proposal: Proposal?
    @State private var changingSetup = false
    /// Kesta Pro is being offered, and what to carry on with once it's bought.
    @State private var held: Step?
    /// Missing only in previews.
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.dismiss) private var dismiss

    private enum Step: Identifiable {
        case start
        case changeSetup

        var id: Self { self }
    }

    /// The block waiting for the athlete's go-ahead.
    struct Proposal {
        let profile: AthleteProfile
        let fitness: FitnessEstimate
        let start: Date
        let result: PlanResult
        /// Sessions still ahead in the plan this would replace.
        let replaced: Int
        /// Until when every session stays easy, after pain or feeling unwell.
        let easyUntil: Date?
        /// The event the last plan was for has been and gone.
        let eventPassed: Bool

        init(from snapshot: TrainingStore.Snapshot, now: Date = .now, calendar: Calendar = .current) {
            let fitness = snapshot.currentFitness
            let start = NextBlock.startDate(after: snapshot.sessions.map(\.record), on: now, calendar: calendar)
            let profile = NextBlock.profile(from: snapshot.profile, after: snapshot.block, fitness: fitness, startingOn: start, calendar: calendar)
            self.profile = profile
            self.fitness = fitness
            self.start = start
            var result = RuleBasedPlanner(calendar: calendar).makeBlock(for: profile, fitness: fitness, startingOn: start)
            // Easy days after pain or feeling unwell carry on into a new plan, so the review
            // shows them as they'll be saved.
            easyUntil = snapshot.block.easyOnlyUntil.flatMap { $0 > max(now, start) ? $0 : nil }
            if let easyUntil {
                result.block.easyOnlyUntil = easyUntil
                result.block.keepEasy(from: start)
            }
            self.result = result
            replaced = snapshot.block.sessions.filter { [.today, .upcoming].contains($0.state(on: now, calendar: calendar)) }.count
            eventPassed = snapshot.profile.goal == .trainForEvent && profile.goal != .trainForEvent
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let proposal {
                    content(proposal)
                }
            }
            .background(KestaColor.ground)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .bottom) {
                if let proposal {
                    VStack(spacing: Spacing.small) {
                        Button(proposal.replaced > 0 ? "Replace my plan" : "Start this block") { take(.start) }
                            .buttonStyle(.primary)
                        Button("Change my setup") { take(.changeSetup) }
                            .buttonStyle(.secondary)
                    }
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                }
            }
            .tint(KestaColor.ink)
        }
        .presentationBackground(KestaColor.ground)
        .onAppear {
            if proposal == nil { proposal = store.snapshot.map { Proposal(from: $0) } }
        }
        .sheet(item: $held) { step in
            environment?.paywall(for: PaywallRequest(trigger: .newPlan)) { carryOn(step) }
        }
        .fullScreenCover(isPresented: $changingSetup) {
            if let proposal {
                OnboardingFlow(store: store, coach: coach, setup: OnboardingSetup(profile: proposal.profile, fitness: proposal.fitness, start: proposal.start, easyUntil: proposal.easyUntil), onClose: { saved in
                    changingSetup = false
                    if saved {
                        environment?.analytics.track(.newPlanStarted)
                        dismiss()
                    }
                })
            }
        }
    }

    private func content(_ proposal: Proposal) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Your next block")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Starts \(Text(proposal.start, format: .dateTime.weekday(.wide).day().month(.wide))), from your fitness now and the setup you gave.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if proposal.replaced > 0 {
                Text("This replaces the \(proposal.replaced) sessions still ahead in your plan. Finished sessions, tests and records stay.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .card()
            }

            PlanCard(block: proposal.result.block, inThread: false)

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                GroupLabel("built for")
                VStack(spacing: 0) {
                    ValueRow(title: "Goal", value: proposal.profile.goal.choiceName)
                    Hairline()
                    ValueRow(title: "Trains on", value: "\(Self.machines(proposal.profile))")
                    Hairline()
                    ValueRow(title: "Longest session", value: "\(proposal.profile.availability.maxSessionMinutes) min")
                }
            }

            ForEach(Array(notes(proposal).enumerated()), id: \.offset) { _, note in
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("If a health answer has changed since you gave it, use Change my setup. Kesta asks again before it plans.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.huge)
    }

    private func notes(_ proposal: Proposal) -> [LocalizedStringResource] {
        let passed: [LocalizedStringResource] = proposal.eventPassed
            ? ["Your event has passed, so this block is for getting fitter. Change your setup to train for another."]
            : []
        let easy: [LocalizedStringResource] = proposal.easyUntil.map {
            ["Every session stays easy until \($0.formatted(.dateTime.weekday(.wide).day().month(.wide))), after what you told Kesta about pain or feeling unwell."]
        } ?? []
        return easy + passed + proposal.result.notes.map(\.message)
    }

    private static func machines(_ profile: AthleteProfile) -> String {
        CardioMode.allCases.filter(profile.modes.contains).map { String(localized: $0.name) }.formatted(.list(type: .and, width: .narrow))
    }

    private func take(_ step: Step) {
        if let environment, !environment.access.allows(.newPlan) {
            held = step
        } else {
            carryOn(step)
        }
    }

    private func carryOn(_ step: Step) {
        switch step {
        case .start: if let proposal { accept(proposal) }
        case .changeSetup: changingSetup = true
        }
    }

    private func accept(_ proposal: Proposal) {
        // The rules built it alone, so nothing claims a coach shaped it.
        store.save(profile: proposal.profile, result: proposal.result, authorship: nil)
        // Undo belongs to the old plan's last change; it must not bring that plan back.
        store.dismissLastEdit()
        environment?.analytics.track(.newPlanStarted)
        dismiss()
    }
}

#if DEBUG
#Preview("Next block") {
    let store = TrainingStore(fileURL: .temporaryDirectory.appending(path: "preview-next-block.json"))
    let profile = AthleteProfile(
        goal: .getFitter, modes: [.outdoorRun, .indoorBike], current: .matching(.intermediate), birthYear: 1990, sex: .female,
        weightKg: 62, heightCm: 168, availability: Availability(weekdays: Set(1...7), maxSessionMinutes: 60, sessionsPerWeek: 4), health: HealthScreen()
    )
    let start = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
    let fitness = FitnessEstimate(vo2Max: 41.2, source: .benchmark(.cooper12Minute), measuredAt: start)
    let _ = store.save(profile: profile, result: RuleBasedPlanner().makeBlock(for: profile, fitness: fitness, startingOn: start), authorship: nil)
    NextBlockReview(store: store, coach: FakeCoach())
}
#endif
