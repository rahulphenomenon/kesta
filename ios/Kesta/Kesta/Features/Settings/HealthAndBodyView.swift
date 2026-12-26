import SwiftUI
import TrainingKit

/// The body answers as text, for changing them after onboarding. A field left alone keeps the
/// stored value exactly, however it was rounded for the screen.
struct BodyForm: Equatable {
    var birthYear: String
    var sex: FormulaSex
    var heightCm: String
    var heightFeet: String
    var heightInches: String
    var weight: String
    var hrMax: String
    var hrRest: String
    let usesMetric: Bool

    init(_ profile: AthleteProfile, usesMetric: Bool = Locale.current.measurementSystem != .us) {
        let inches = Int((profile.heightCm / 2.54).rounded())
        birthYear = String(profile.birthYear)
        sex = profile.sex
        heightCm = String(Int(profile.heightCm.rounded()))
        heightFeet = String(inches / 12)
        heightInches = String(inches % 12)
        weight = String(Int((usesMetric ? profile.weightKg : profile.weightKg * Self.poundsPerKilogram).rounded()))
        hrMax = profile.hrMax.map { String($0.value) } ?? ""
        hrRest = profile.hrRest.map { String($0.value) } ?? ""
        self.usesMetric = usesMetric
    }

    private static let poundsPerKilogram = 2.20462

    /// What's wrong with the first field that can't be used, or `nil` when everything can.
    func problem(on date: Date = .now, calendar: Calendar = .current) -> LocalizedStringResource? {
        let age = Int(birthYear).map { calendar.component(.year, from: date) - $0 }
        guard birthYear.count == 4, let age, (0...OnboardingModel.maximumAge).contains(age) else { return "Check the birth year." }
        if age < TrainingRules.minimumAge { return "Kesta is for adults 18 and over." }
        guard let height = typedHeight, OnboardingModel.heightRange.contains(height) else { return "Check the height." }
        guard let typedWeight, OnboardingModel.weightRange.contains(typedWeight) else { return "Check the weight." }
        if !hrMax.isEmpty, !(120...220).contains(Int(hrMax) ?? 0) { return "A maximum heart rate is between 120 and 220 bpm." }
        if !hrRest.isEmpty, !(30...100).contains(Int(hrRest) ?? 0) { return "A resting heart rate is between 30 and 100 bpm." }
        return nil
    }

    /// The profile with what was changed here, or `nil` while a field can't be used.
    func applied(to profile: AthleteProfile, on date: Date = .now) -> AthleteProfile? {
        guard problem(on: date) == nil else { return nil }
        let before = BodyForm(profile, usesMetric: usesMetric)
        var changed = profile
        changed.sex = sex
        if birthYear != before.birthYear, let year = Int(birthYear) { changed.birthYear = year }
        if [heightCm, heightFeet, heightInches] != [before.heightCm, before.heightFeet, before.heightInches], let typedHeight { changed.heightCm = typedHeight }
        if weight != before.weight, let typedWeight { changed.weightKg = typedWeight }
        if hrMax != before.hrMax { changed.hrMax = entered(hrMax, on: date) }
        if hrRest != before.hrRest { changed.hrRest = entered(hrRest, on: date) }
        return changed
    }

    private func entered(_ text: String, on date: Date) -> Measured<Int>? {
        Int(text).map { Measured($0, provenance: OnboardingModel.enteredByAthlete, recordedAt: date) }
    }

    private var typedHeight: Double? {
        usesMetric ? Self.number(heightCm) : Self.number(heightFeet).map { ($0 * 12 + (Self.number(heightInches) ?? 0)) * 2.54 }
    }

    private var typedWeight: Double? {
        Self.number(weight).map { usesMetric ? $0 : $0 / Self.poundsPerKilogram }
    }

    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }
}

/// The health answers and body figures the plan is built on, always open to change.
///
/// An answer that makes training safer applies the moment it's given: no review, no button.
/// Anything that would allow harder work, or changes the figures, shows what it does to the plan
/// first, like every other plan change.
struct HealthAndBodyView: View {
    let store: TrainingStore
    @State private var health = HealthScreen()
    @State private var form: BodyForm?
    @State private var pending: PendingPlanEdit?
    @State private var message: LocalizedStringResource?
    /// Said once a safer answer has already changed the plan.
    @State private var easedNow = false
    @FocusState private var focus: InputField?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                safety
                if form != nil { figures }
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KestaColor.ground)
        .navigationTitle("Health and body")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaBar(edge: .bottom) {
            if hasChanges {
                Button("Review the changes", action: review)
                    .buttonStyle(.primary)
                    .disabled(form?.problem() != nil)
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
            }
        }
        .sheet(item: $pending) { pending in
            PlanChangeSheet(pending: pending) {
                // Worked out again from the plan as it is now, which may have moved on since.
                if let changed = changedProfile, case .success(let result) = store.preview(profile: changed) {
                    store.apply(result, title: pending.title)
                }
                dismiss()
            }
        }
        .onAppear { if form == nil { load() } }
        .onChange(of: health) { _, new in tighten(toward: new) }
    }

    // MARK: Health answers

    private var safety: some View {
        SettingsGroup("anything that applies now", footer: "An answer that limits intensity changes your plan at once. Kesta isn't a medical device and doesn't give medical advice.") {
            ToggleRow(title: "A heart condition", isOn: $health.heartCondition)
            Hairline()
            ToggleRow(title: "Chest pain during exercise", isOn: $health.chestPain)
            Hairline()
            ToggleRow(title: "Dizziness or fainting", isOn: $health.dizziness)
            Hairline()
            ToggleRow(title: "A current injury", isOn: $health.injury)
            Hairline()
            ToggleRow(title: "Pregnancy", isOn: $health.pregnancy)
            if health.hasFlag {
                Hairline()
                ToggleRow(title: "My doctor has cleared me for hard exercise", isOn: $health.clearedByDoctor)
            }
            if easedNow {
                Hairline()
                Text("Done. Every session from today stays at Steady or easier.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Spacing.medium)
            }
        }
    }

    // MARK: Body

    @ViewBuilder
    private var figures: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            SectionTitle("What the fitness formulas use")
            NumberField(label: "Birth year", text: text(\.birthYear), unit: "", field: .birthYear, focus: $focus)
            if form?.usesMetric == true {
                NumberField(label: "Height", text: text(\.heightCm), unit: "cm", field: .height, focus: $focus)
            } else {
                NumberField(label: "Height, feet", text: text(\.heightFeet), unit: "ft", field: .height, focus: $focus)
                NumberField(label: "Height, inches", text: text(\.heightInches), unit: "in", field: .heightInches, focus: $focus)
            }
            NumberField(label: "Weight", text: text(\.weight), unit: form?.usesMetric == true ? "kg" : "lb", allowsDecimal: true, field: .weight, focus: $focus)
        }
        .environment(\.inputOrder, inputOrder)

        VStack(alignment: .leading, spacing: Spacing.small) {
            SectionTitle("Sex, for the formulas")
            FlowRow(FormulaSex.allCases) { sex in
                ChoiceChip(title: sex.choiceName, isSelected: form?.sex == sex, isNumeric: false) { form?.sex = sex }
            }
        }

        VStack(alignment: .leading, spacing: Spacing.small) {
            SectionTitle("Measured heart rates")
            NumberField(label: "Maximum", text: text(\.hrMax), unit: "bpm", field: .hrMax, focus: $focus)
            NumberField(label: "Resting", text: text(\.hrRest), unit: "bpm", field: .hrRest, focus: $focus)
            Text("Leave these empty if you haven't measured them. Kesta then works from your age.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let problem = form?.problem(), focus == nil {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .environment(\.inputOrder, inputOrder)
    }

    private var inputOrder: [InputField] {
        [.birthYear, .height] + (form?.usesMetric == true ? [] : [.heightInches]) + [.weight, .hrMax, .hrRest]
    }

    private func text(_ field: WritableKeyPath<BodyForm, String>) -> Binding<String> {
        Binding { form?[keyPath: field] ?? "" } set: { form?[keyPath: field] = $0 }
    }

    // MARK: Changing them

    private var hasChanges: Bool {
        guard let profile = store.snapshot?.profile, let form else { return false }
        return health != profile.health || form != BodyForm(profile, usesMetric: form.usesMetric)
    }

    private func load() {
        guard let profile = store.snapshot?.profile else { return }
        health = profile.health
        form = BodyForm(profile)
    }

    /// Applies the safer part of what's switched on right away. What's left to review is only
    /// what would ease a limit.
    private func tighten(toward new: HealthScreen) {
        message = nil
        guard var profile = store.snapshot?.profile else { return }
        let safer = profile.health.tightened(toward: new)
        guard safer != profile.health else {
            if !new.hasFlag, new.clearedByDoctor { health.clearedByDoctor = false }
            return
        }
        // A clearance given for something else doesn't cover a new answer.
        health.clearedByDoctor = safer.clearedByDoctor && new.clearedByDoctor
        profile.health = safer
        replan(with: profile)
        easedNow = TrainingRules.intensityCap(for: profile) == .steady
        if easedNow { AccessibilityNotification.Announcement(String(localized: "Done. Every session from today stays at Steady or easier.")).post() }
    }

    /// The profile as it stands, with what was changed here.
    private var changedProfile: AthleteProfile? {
        guard let current = store.snapshot?.profile, var changed = form?.applied(to: current) else { return nil }
        changed.health = health
        return changed
    }

    private func review() {
        focus = nil
        guard let current = store.snapshot?.profile, let changed = changedProfile else { return }
        if TrainingRules.tightensSafety(from: current, to: changed, on: .now) {
            replan(with: changed)
            return dismiss()
        }
        switch store.preview(profile: changed) {
        case .success(let result) where result.revision.isEmpty:
            // The sessions stay as they are; the figures behind the zones change.
            replan(with: changed)
            dismiss()
        case .success(let result):
            pending = PendingPlanEdit(title: String(localized: "Health and body"), result: result)
        case .failure(.nothingToChange):
            dismiss()
        case .failure(let refusal):
            message = refusal.message
        }
    }

    private func replan(with profile: AthleteProfile) {
        guard let snapshot = store.snapshot else { return }
        let revision = RuleBasedPlanner().replan(snapshot.block, for: profile, from: .now, guidance: snapshot.authorship?.guidance)
        store.apply(PlanEditResult(revision: revision, profile: profile), title: String(localized: "Health and body"))
        // Undoing an earlier change would bring back the answers from before this one.
        store.dismissLastEdit()
    }
}

#if DEBUG
#Preview("Health and body") {
    let store = TrainingStore(fileURL: .temporaryDirectory.appending(path: "preview-health.json"))
    let profile = AthleteProfile(
        goal: .getFitter, modes: [.outdoorRun, .indoorBike], current: .matching(.intermediate), birthYear: 1990, sex: .female,
        weightKg: 62, heightCm: 168, availability: Availability(weekdays: Set(1...7), maxSessionMinutes: 60, sessionsPerWeek: 4), health: HealthScreen()
    )
    let fitness = FitnessEstimate(vo2Max: 41.2, source: .benchmark(.cooper12Minute), measuredAt: .now)
    let _ = store.save(profile: profile, result: RuleBasedPlanner().makeBlock(for: profile, fitness: fitness, startingOn: .now), authorship: nil)
    NavigationStack { HealthAndBodyView(store: store) }
}
#endif
