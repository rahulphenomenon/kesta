import SwiftUI
import TrainingKit

/// One onboarding question, by step.
struct OnboardingStepView: View {
    let step: OnboardingStep
    /// Every step shown on this device, for the progress bars.
    let steps: [OnboardingStep]
    @Bindable var model: OnboardingModel
    let onContinue: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var connecting = false

    var body: some View {
        StepScaffold(
            title: title,
            why: why,
            actionTitle: actionTitle,
            canContinue: model.isComplete(step) && !connecting,
            onContinue: primaryAction,
            secondaryTitle: secondaryTitle,
            onSecondary: secondaryTitle == nil ? nil : { secondaryAction() }
        ) {
            switch step {
            case .goal: GoalStep(model: model)
            case .cardio: CardioStep(model: model)
            case .routine: RoutineStep(model: model)
            case .appleHealth: AppleHealthStep()
            case .fitness: FitnessStep(model: model)
            case .body: BodyStep(model: model)
            case .schedule: ScheduleStep(model: model)
            case .health: HealthStep(model: model)
            case .coaching: CoachingStep()
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                StepProgress(current: steps.firstIndex(of: step) ?? 0, total: steps.count)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Apple Health asks once; after that its step just continues.
    private var healthAsked: Bool { environment.health.access == .asked }
    private var secondaryTitle: LocalizedStringResource? {
        switch step {
        case .appleHealth: healthAsked ? nil : "Not now"
        case .coaching: "Keep it on this iPhone"
        default: nil
        }
    }

    private var actionTitle: LocalizedStringResource {
        switch step {
        case .appleHealth: healthAsked ? "Continue" : "Connect Apple Health"
        case .coaching: "Allow and build my plan"
        default: "Continue"
        }
    }

    private func secondaryAction() {
        if step == .coaching { environment.preferences.cloudCoaching = false }
        onContinue()
    }

    private func primaryAction() {
        if step == .coaching { environment.preferences.cloudCoaching = true }
        guard step == .appleHealth, !healthAsked else { return onContinue() }
        connecting = true
        Task {
            await environment.health.requestAccess()
            // A VO2 max from Health becomes the fitness answer, unless one was already chosen.
            model.fill(from: await environment.health.snapshot(), choosingFitness: model.fitnessAnswer == .notSure)
            connecting = false
            onContinue()
        }
    }

    private var title: LocalizedStringResource {
        switch step {
        case .goal: "What do you want from training?"
        case .cardio: "What will you train on?"
        case .routine: "How do you train now?"
        case .appleHealth: "Connect Apple Health"
        case .fitness: "Do you know your fitness?"
        case .body: "A few basics"
        case .schedule: "When can you train?"
        case .health: "A quick safety check"
        case .coaching: "Coaching from the cloud?"
        }
    }

    /// Why we ask, only where the question alone doesn't say.
    private var why: LocalizedStringResource? {
        switch step {
        case .goal, .routine: nil
        case .cardio: "Pick everything you can use. Sessions are spread across them."
        case .appleHealth: "Kesta fills in what Health already knows and saves each session there."
        case .fitness: "This sets your starting VO2 max. A fitness test later makes it more accurate."
        case .body: "Heart-rate targets and fitness norms depend on these."
        case .schedule: "Your plan fits your week and never runs over your time."
        case .health: "Intervals are demanding. Turn on anything that applies to you."
        case .coaching: "Kesta's coach can use Google's Gemini models for richer plans and a natural voice, or stay on this iPhone. Your training rules are the same either way."
        }
    }
}

// MARK: - Steps

private struct GoalStep: View {
    @Bindable var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Spacing.medium) {
            SelectionCard(title: "Get fitter", detail: "Raise your cardio fitness and keep it there.", isSelected: model.goal == .getFitter) { model.goal = .getFitter }
            SelectionCard(title: "Train for an event", detail: "A race, a ride, a big hike.", isSelected: model.goal == .trainForEvent) { model.goal = .trainForEvent }
            if model.goal == .trainForEvent {
                EventDateRow(date: $model.eventDate)
                    .transition(.opacity)
            }
            SelectionCard(title: "Come back from a break", detail: "Rebuild steadily after time off.", isSelected: model.goal == .comeBack) { model.goal = .comeBack }
        }
        .animation(reduceMotion ? nil : .kesta, value: model.goal)
    }
}

private struct CardioStep: View {
    @Bindable var model: OnboardingModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: Spacing.medium) {
            ForEach(CardioMode.allCases, id: \.self) { mode in
                ModeTile(mode: mode, isSelected: model.modes.contains(mode)) {
                    if model.modes.contains(mode) { model.modes.remove(mode) } else { model.modes.insert(mode) }
                }
            }
        }
    }
}

/// A compact tile for a cardio mode: its figure and name, outlined and checked when chosen.
private struct ModeTile: View {
    let mode: CardioMode
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: mode.symbol)
                        .font(.title2)
                        .foregroundStyle(isSelected ? KestaColor.ink : KestaColor.inkMuted)
                        .symbolEffect(.bounce.up, options: .nonRepeating, value: reduceMotion ? false : isSelected)
                    Spacer(minLength: Spacing.small)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? KestaColor.ink : KestaColor.inkFaint)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityHidden(true)
                Spacer(minLength: Spacing.medium)
                Text(mode.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(KestaColor.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Spacing.large)
            // Symbols differ in height, so the name sits on the tile's bottom edge, and tiles in a
            // row share a height: every name lines up.
            .frame(maxWidth: .infinity, minHeight: 92, maxHeight: .infinity, alignment: .topLeading)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(isSelected ? KestaColor.ink : .clear, lineWidth: 1.5)
            }
            .contentShape(.rect(cornerRadius: Radius.card))
            .animation(reduceMotion ? nil : .kesta, value: isSelected)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RoutineStep: View {
    @Bindable var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lengths = [15, 20, 30, 45, 60, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Cardio sessions in a usual week")
                CountStepper(label: "Cardio sessions in a usual week", value: $model.sessionsPerWeek, range: 0...7, unit: "sessions a week")
            }

            if model.sessionsPerWeek > 0 {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    SectionTitle("Each one usually lasts")
                    FlowRow(lengths) { minutes in
                        ChoiceChip(title: "\(minutes) min", isSelected: model.typicalMinutes == minutes) { model.typicalMinutes = minutes }
                    }
                }
                .transition(.opacity)

                VStack(alignment: .leading, spacing: Spacing.small) {
                    SectionTitle("And usually feels")
                    VStack(spacing: Spacing.medium) {
                        SelectionCard(title: "Easy", detail: "You could chat the whole time.", isSelected: model.usualEffort == .easy) { model.usualEffort = .easy }
                        SelectionCard(title: "Steady", detail: "Short sentences, steady breathing.", isSelected: model.usualEffort == .moderate) { model.usualEffort = .moderate }
                        SelectionCard(title: "Hard", detail: "A few words at a time, at least in parts.", isSelected: model.usualEffort == .hard) { model.usualEffort = .hard }
                    }
                }
                .transition(.opacity)
            } else {
                Text("Your plan starts gently.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .kesta, value: model.sessionsPerWeek > 0)
    }
}

/// Apple Health, said plainly: what Kesta reads, what it saves, and where live heart rate comes
/// from. The action at the bottom shows the system sheet.
private struct AppleHealthStep: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Kesta reads")
                RuleList(items: [
                    "Heart rate during sessions",
                    "VO2 max",
                    "Resting heart rate",
                    "Age, sex, height and weight",
                ])
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Kesta saves")
                RuleList(items: ["Each session as a workout, with its route outdoors"])
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Live heart rate")
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Text("Heart-rate AirPods or a Bluetooth heart-rate strap send it to Kesta through Apple Health. Without one, sessions coach you by effort.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
            .accessibilityElement(children: .combine)

            Text(environment.health.access == .asked
                ? "Connected. To change what Kesta can read, open the Health app."
                : "Apple Health asks what to share. You can change it any time in the Health app.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        // After a relaunch, learn whether Kesta already asked, so the action says Continue.
        .task { await environment.health.refreshAccess() }
    }
}

/// What cloud coaching shares, with whom, and what happens without it.
private struct CoachingStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Sent to Google, through Firebase")
                RuleList(items: [
                    "Your answers here: goal, machines, schedule, age, sex, height, weight, fitness and the safety check",
                    "Your plan, and summaries of finished sessions: times, effort and heart rate",
                    "Lines Kesta speaks during sessions, to make the voice",
                ])
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Without it")
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Text("Apple's on-device model writes your plan's shape and coaching notes, or Kesta's own words where this iPhone doesn't have Apple Intelligence. The iPhone's voice speaks.")
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
            .accessibilityElement(children: .combine)

            Text("Kesta never uses your data for ads or sells it. You can change this any time in Settings.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Plain hairline rows of short facts.
private struct RuleList: View {
    let items: [LocalizedStringResource]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider().overlay(KestaColor.hairline) }
                Text(item)
                    .font(.body)
                    .foregroundStyle(KestaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Spacing.small)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FitnessStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var focus: InputField?
    @Environment(AppEnvironment.self) private var environment
    @State private var reading = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Spacing.medium) {
            if environment.health.isAvailable {
                SelectionCard(title: "From Apple Health", detail: healthDetail, isSelected: model.fitnessAnswer == .appleHealth) {
                    if model.healthVO2Max != nil {
                        model.fitnessAnswer = .appleHealth
                    } else {
                        Task { await readHealth() }
                    }
                }
                .disabled(reading || (model.checkedHealth && model.healthVO2Max == nil))
            }

            SelectionCard(title: "Not sure", detail: "Kesta estimates it from your answers.", isSelected: model.fitnessAnswer == .notSure) { model.fitnessAnswer = .notSure }

            SelectionCard(title: "12-minute run", detail: "How far you ran in 12 minutes.", isSelected: model.fitnessAnswer == .twelveMinuteRun) {
                model.fitnessAnswer = .twelveMinuteRun
                focusSoon(.cooperDistance)
            }
            if model.fitnessAnswer == .twelveMinuteRun {
                NumberField(label: "Distance", text: $model.cooperDistance, unit: model.usesMetric ? "m" : "mi", allowsDecimal: !model.usesMetric, field: .cooperDistance, focus: $focus)
                    .transition(.opacity)
            }

            SelectionCard(title: "1.5-mile run", detail: "Your best recent time.", isSelected: model.fitnessAnswer == .oneAndHalfMile) {
                model.fitnessAnswer = .oneAndHalfMile
                focusSoon(.mileMinutes)
            }
            if model.fitnessAnswer == .oneAndHalfMile {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.small) { mileFields }
                    VStack(spacing: Spacing.small) { mileFields }
                }
                .transition(.opacity)
            }

            SelectionCard(title: "Lab test", detail: "A VO2 max measured in a lab.", isSelected: model.fitnessAnswer == .lab) {
                model.fitnessAnswer = .lab
                focusSoon(.labValue)
            }
            if model.fitnessAnswer == .lab {
                NumberField(label: "VO2 max", text: $model.labValue, unit: "ml/kg/min", allowsDecimal: true, field: .labValue, focus: $focus)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .kesta, value: model.fitnessAnswer)
        .environment(\.inputOrder, [.cooperDistance, .mileMinutes, .mileSeconds, .labValue].filter(isShown))
    }

    @ViewBuilder private var mileFields: some View {
        NumberField(label: "Minutes", text: $model.mileMinutes, unit: "min", field: .mileMinutes, focus: $focus)
        NumberField(label: "Seconds", text: $model.mileSeconds, unit: "s", field: .mileSeconds, focus: $focus)
    }

    /// Focuses a field once it has appeared, so the keyboard scrolls it into view.
    private func focusSoon(_ field: InputField) {
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            focus = field
        }
    }

    private func isShown(_ field: InputField) -> Bool {
        switch field {
        case .cooperDistance: model.fitnessAnswer == .twelveMinuteRun
        case .mileMinutes, .mileSeconds: model.fitnessAnswer == .oneAndHalfMile
        case .labValue: model.fitnessAnswer == .lab
        default: false
        }
    }

    private var healthDetail: LocalizedStringResource {
        if reading { return "Reading Apple Health…" }
        if let vo2 = model.healthVO2Max {
            let sameYear = Calendar.current.isDate(vo2.recordedAt, equalTo: .now, toGranularity: .year)
            let date = sameYear ? vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated)) : vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated).year())
            return "\(vo2.value.formatted(.number.precision(.fractionLength(1)))) ml/kg/min, recorded \(date)."
        }
        if model.checkedHealth { return "No VO2 max in Apple Health, or it isn't shared with Kesta." }
        return "Uses the latest VO2 max in Apple Health."
    }

    private func readHealth() async {
        reading = true
        await environment.health.requestAccess()
        model.fill(from: await environment.health.snapshot(), choosingFitness: true)
        reading = false
    }
}

private struct BodyStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var focus: InputField?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            if environment.health.isAvailable {
                if model.filledBodyFromHealth {
                    Text("Filled in from Apple Health. Check each value.")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                } else if !model.checkedHealth {
                    Button {
                        Task {
                            await environment.health.requestAccess()
                            model.fill(from: await environment.health.snapshot())
                        }
                    } label: {
                        Label("Fill in from Apple Health", systemImage: "heart.text.square")
                    }
                    .buttonStyle(.secondary)
                }
            }
            VStack(spacing: Spacing.medium) {
                NumberField(label: "Birth year", text: $model.birthYear, unit: "", field: .birthYear, focus: $focus)
                if model.usesMetric {
                    NumberField(label: "Height", text: $model.heightCm, unit: "cm", field: .height, focus: $focus)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.small) { imperialHeight }
                        VStack(spacing: Spacing.medium) { imperialHeight }
                    }
                }
                NumberField(label: "Weight", text: $model.weight, unit: model.usesMetric ? "kg" : "lb", allowsDecimal: true, field: .weight, focus: $focus)
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Sex, for the fitness formulas")
                FlowRow([FormulaSex.female, .male, .unspecified]) { sex in
                    ChoiceChip(title: sex.choiceName, isSelected: model.sex == sex, isNumeric: false) { model.sex = sex }
                }
                if model.sex == .unspecified {
                    Text("Kesta uses the midpoint and labels the result an estimate.")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: Spacing.medium) {
                Toggle(isOn: $model.knowsHeartRates.animation(reduceMotion ? nil : .kesta)) {
                    VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                        Text("I know my heart rates")
                            .font(.headline)
                            .foregroundStyle(KestaColor.ink)
                        Text("A measured max and resting heart rate make your targets more accurate.")
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                .toggleStyle(.kesta)
                .padding(Spacing.large)
                .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
                if model.knowsHeartRates {
                    NumberField(label: "Max heart rate", text: $model.hrMax, unit: "bpm", field: .hrMax, focus: $focus)
                    NumberField(label: "Resting heart rate", text: $model.hrRest, unit: "bpm", field: .hrRest, focus: $focus)
                }
                if let resting = model.usedHealthRestingHeartRate {
                    Text("Resting heart rate \(resting.value) bpm, from Apple Health.")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }

            if let issue = model.bodyIssue {
                Notice(symbol: "exclamationmark.circle", text: issue == .underage
                    ? "Kesta is for adults 18 and over."
                    : "Check your heart rates. Max is usually 120–220 bpm and resting 30–100 bpm.")
            }
        }
        .environment(\.inputOrder, fieldOrder)
        // Already connected: fill in what Health knows without asking for a tap.
        .task {
            guard environment.health.access == .asked, !model.checkedHealth else { return }
            model.fill(from: await environment.health.snapshot())
        }
    }

    @ViewBuilder private var imperialHeight: some View {
        NumberField(label: "Height", text: $model.heightFeet, unit: "ft", field: .height, focus: $focus)
        // The unit says inches on screen; VoiceOver hears the whole name.
        NumberField(label: "", text: $model.heightInches, unit: "in", field: .heightInches, focus: $focus, spokenLabel: "Height, inches")
    }

    private var fieldOrder: [InputField] {
        var order: [InputField] = [.birthYear, .height]
        if !model.usesMetric { order.append(.heightInches) }
        order.append(.weight)
        if model.knowsHeartRates { order += [.hrMax, .hrRest] }
        return order
    }
}

private struct ScheduleStep: View {
    @Bindable var model: OnboardingModel
    private let lengths = [20, 30, 45, 60, 90]
    private let calendar = Calendar.current

    var body: some View {
        let tooFew = model.weekdays.count < model.daysPerWeek
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("How many days a week")
                CountStepper(label: "Training days a week", value: $model.daysPerWeek, range: 2...6, unit: "days a week")
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Which days are open")
                WeekdayPicker(selection: $model.weekdays)
                Text(tooFew
                    ? "Leave at least \(model.daysPerWeek) days open, or train fewer days."
                    : "Tap a day to rule it out. Hard sessions are kept apart.")
                    .font(.footnote)
                    .foregroundStyle(tooFew ? KestaColor.ink : KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Longest session that fits")
                FlowRow(lengths) { minutes in
                    ChoiceChip(title: "\(minutes) min", isSelected: model.maxSessionMinutes == minutes) { model.maxSessionMinutes = minutes }
                }
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Day with the most time")
                let order = WeekdayPicker.weekOrder(calendar).filter(model.weekdays.contains)
                FlowRow([0] + order) { weekday in
                    ChoiceChip(
                        title: weekday == 0 ? "Any" : "\(calendar.shortWeekdaySymbols[weekday - 1])",
                        isSelected: (model.longDay ?? 0) == weekday,
                        accessibilityName: weekday == 0 ? "Any day" : "\(calendar.weekdaySymbols[weekday - 1])"
                    ) { model.longDay = weekday == 0 ? nil : weekday }
                }
                Text("The week's longest session goes here.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .onChange(of: model.weekdays) { _, days in
            if let long = model.longDay, !days.contains(long) { model.longDay = nil }
        }
    }
}

private struct HealthStep: View {
    @Bindable var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(spacing: 0) {
                HealthToggle(title: "A heart condition", isOn: $model.health.heartCondition)
                Divider().overlay(KestaColor.hairline)
                HealthToggle(title: "Chest pain during exercise", isOn: $model.health.chestPain)
                Divider().overlay(KestaColor.hairline)
                HealthToggle(title: "Dizziness or fainting", isOn: $model.health.dizziness)
                Divider().overlay(KestaColor.hairline)
                HealthToggle(title: "A current injury", isOn: $model.health.injury)
                Divider().overlay(KestaColor.hairline)
                HealthToggle(title: "Pregnancy", isOn: $model.health.pregnancy)
            }
            .padding(.horizontal, Spacing.large)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))

            if model.health.hasFlag {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Notice(symbol: "stethoscope", text: "Check with your doctor before hard intervals. Until you confirm clearance, every session stays at Steady or easier.")
                    Toggle(isOn: $model.health.clearedByDoctor) {
                        Text("My doctor has cleared me for hard exercise")
                            .foregroundStyle(KestaColor.ink)
                    }
                    .toggleStyle(.kesta)
                    .padding(Spacing.large)
                    .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
                }
                .transition(.opacity)
            }

            Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(reduceMotion ? nil : .kesta, value: model.health.hasFlag)
    }
}

private struct HealthToggle: View {
    let title: LocalizedStringResource
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).foregroundStyle(KestaColor.ink)
        }
        .toggleStyle(.kesta)
        .frame(minHeight: 52)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

// MARK: - Small pieces

struct SectionTitle: View {
    let text: LocalizedStringResource

    init(_ text: LocalizedStringResource) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(KestaColor.inkMuted)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Notice: View {
    /// A glyph that carries meaning, or `nil` for words alone.
    let symbol: String?
    let text: LocalizedStringResource

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}

/// Lays out chips in rows that wrap.
struct FlowRow<Item: Hashable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    init(_ items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        FlowLayout(spacing: Spacing.small) {
            ForEach(items, id: \.self) { content($0) }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Mode copy

extension FormulaSex {
    var choiceName: LocalizedStringResource {
        switch self {
        case .female: "Female"
        case .male: "Male"
        case .unspecified: "Prefer not to say"
        }
    }
}

extension CardioMode {
    var name: LocalizedStringResource {
        switch self {
        case .outdoorRun: "Running outdoors"
        case .treadmill: "Treadmill"
        case .outdoorRide: "Cycling outdoors"
        case .indoorBike: "Indoor bike"
        case .rower: "Rowing machine"
        case .skiErg: "Ski erg"
        case .elliptical: "Elliptical"
        case .airBike: "Air bike"
        case .walkHike: "Brisk walking or hiking"
        case .swim: "Swimming"
        }
    }

    var symbol: String {
        switch self {
        case .outdoorRun: "figure.run"
        case .treadmill: "figure.run.treadmill"
        case .outdoorRide: "figure.outdoor.cycle"
        case .indoorBike: "figure.indoor.cycle"
        case .rower: "figure.rower"
        case .skiErg: "figure.skiing.crosscountry"
        case .elliptical: "figure.elliptical"
        case .airBike: "figure.indoor.cycle"
        case .walkHike: "figure.hiking"
        case .swim: "figure.pool.swim"
        }
    }
}

/// The event day, picked inline. The plan is fitted to the weeks before it (6–12).
private struct EventDateRow: View {
    @Binding var date: Date?
    private let calendar = Calendar.current

    var body: some View {
        let earliest = calendar.date(byAdding: .weekOfYear, value: 2, to: .now) ?? .now
        let latest = calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
        let suggested = calendar.date(byAdding: .weekOfYear, value: 10, to: .now) ?? .now
        DatePicker(selection: Binding(get: { date ?? suggested }, set: { date = $0 }), in: earliest...latest, displayedComponents: .date) {
            Text("Event date")
                .foregroundStyle(KestaColor.ink)
        }
        .padding(.horizontal, Spacing.large)
        .frame(minHeight: 52)
        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
        .onAppear { if date == nil { date = suggested } }
    }
}
