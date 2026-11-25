import SwiftUI
import TrainingKit

/// One onboarding question, by step.
struct OnboardingStepView: View {
    let step: OnboardingStep
    @Bindable var model: OnboardingModel
    let onContinue: () -> Void

    var body: some View {
        StepScaffold(
            title: title,
            why: why,
            actionTitle: step == .health ? "Build my plan" : "Continue",
            canContinue: model.isComplete(step),
            onContinue: onContinue
        ) {
            switch step {
            case .goal: GoalStep(model: model)
            case .cardio: CardioStep(model: model)
            case .routine: RoutineStep(model: model)
            case .fitness: FitnessStep(model: model)
            case .body: BodyStep(model: model)
            case .schedule: ScheduleStep(model: model)
            case .health: HealthStep(model: model)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { StepProgress(value: step.progress) }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: LocalizedStringResource {
        switch step {
        case .goal: "What do you want from training?"
        case .cardio: "What do you want to train on?"
        case .routine: "How do you train now?"
        case .fitness: "Do you know your fitness?"
        case .body: "A few basics"
        case .schedule: "When can you train?"
        case .health: "A quick safety check"
        }
    }

    private var why: LocalizedStringResource {
        switch step {
        case .goal: "So your plan aims at the right target."
        case .cardio: "Pick everything you'll use. Your plan spreads sessions across them."
        case .routine: "Your plan starts where you are."
        case .fitness: "This sets your starting point. A fitness test later makes it more accurate."
        case .body: "Heart-rate targets and fitness norms depend on these."
        case .schedule: "We fit the plan to your week and never go over your time."
        case .health: "Intervals are demanding. Turn on anything that applies."
        }
    }
}

// MARK: - Steps

private struct GoalStep: View {
    @Bindable var model: OnboardingModel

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
        .animation(.snappy, value: model.goal)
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

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: mode.symbol)
                        .font(.title2)
                        .foregroundStyle(isSelected ? KestaColor.ink : KestaColor.inkMuted)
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
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RoutineStep: View {
    @Bindable var model: OnboardingModel
    private let lengths = [15, 20, 30, 45, 60, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Cardio sessions a week")
                HStack {
                    Text(model.sessionsPerWeek.formatted())
                        .font(.figure(.largeTitle))
                        .foregroundStyle(KestaColor.ink)
                        .contentTransition(.numericText(value: Double(model.sessionsPerWeek)))
                        .animation(.snappy, value: model.sessionsPerWeek)
                    Spacer()
                    Stepper("Cardio sessions a week", value: $model.sessionsPerWeek, in: 0...7)
                        .labelsHidden()
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.small)
                .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            }

            if model.sessionsPerWeek > 0 {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    SectionTitle("Usually lasting")
                    FlowRow(lengths) { minutes in
                        ChoiceChip(title: "\(minutes) min", isSelected: model.typicalMinutes == minutes) { model.typicalMinutes = minutes }
                    }
                }
                .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Usually feels")
                VStack(spacing: Spacing.medium) {
                    SelectionCard(title: "Easy", detail: "You could chat the whole time.", isSelected: model.usualEffort == .easy) { model.usualEffort = .easy }
                    SelectionCard(title: "Moderate", detail: "Short sentences, steady breathing.", isSelected: model.usualEffort == .moderate) { model.usualEffort = .moderate }
                    SelectionCard(title: "Hard", detail: "A few words at a time, at least in parts.", isSelected: model.usualEffort == .hard) { model.usualEffort = .hard }
                }
            }
        }
        .animation(.snappy, value: model.sessionsPerWeek > 0)
    }
}

private struct FitnessStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var focus: InputField?
    @Environment(AppEnvironment.self) private var environment
    @State private var reading = false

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
                .disabled(reading)
            }

            SelectionCard(title: "Not sure", detail: "We'll estimate it from your answers.", isSelected: model.fitnessAnswer == .notSure) { model.fitnessAnswer = .notSure }

            SelectionCard(title: "12-minute run", detail: "The distance you covered in 12 minutes.", isSelected: model.fitnessAnswer == .twelveMinuteRun) { model.fitnessAnswer = .twelveMinuteRun }
            if model.fitnessAnswer == .twelveMinuteRun {
                NumberField(label: "Distance", text: $model.cooperDistance, unit: model.usesMetric ? "m" : "mi", allowsDecimal: !model.usesMetric, field: .cooperDistance, focus: $focus)
                    .transition(.opacity)
            }

            SelectionCard(title: "1.5-mile run", detail: "Your best recent time.", isSelected: model.fitnessAnswer == .oneAndHalfMile) { model.fitnessAnswer = .oneAndHalfMile }
            if model.fitnessAnswer == .oneAndHalfMile {
                HStack(spacing: Spacing.small) {
                    NumberField(label: "Minutes", text: $model.mileMinutes, unit: "min", field: .mileMinutes, focus: $focus)
                    NumberField(label: "Seconds", text: $model.mileSeconds, unit: "s", field: .mileSeconds, focus: $focus)
                }
                .transition(.opacity)
            }

            SelectionCard(title: "Lab test", detail: "A measured VO2 max value.", isSelected: model.fitnessAnswer == .lab) { model.fitnessAnswer = .lab }
            if model.fitnessAnswer == .lab {
                NumberField(label: "VO2 max", text: $model.labValue, unit: "ml/kg/min", allowsDecimal: true, field: .labValue, focus: $focus)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: model.fitnessAnswer)
    }

    private var healthDetail: LocalizedStringResource {
        if reading { return "Reading Apple Health…" }
        if let vo2 = model.healthVO2Max {
            let sameYear = Calendar.current.isDate(vo2.recordedAt, equalTo: .now, toGranularity: .year)
            let date = sameYear ? vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated)) : vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated).year())
            return "\(vo2.value.formatted(.number.precision(.fractionLength(1)))) ml/kg/min, measured \(date)."
        }
        if model.checkedHealth { return "None found, or not shared with Kesta. An Apple Watch measures it on outdoor walks and runs." }
        return "Uses the cardio fitness your Apple Watch measures."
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

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            if environment.health.isAvailable {
                if model.filledBodyFromHealth {
                    Text("Filled in from Apple Health. Check each value.")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                } else {
                    Button {
                        Task {
                            await environment.health.requestAccess()
                            model.fill(from: await environment.health.snapshot())
                        }
                    } label: {
                        Label("Fill from Apple Health", systemImage: "heart.text.square")
                    }
                    .buttonStyle(.secondary)
                }
            }
            VStack(spacing: Spacing.medium) {
                NumberField(label: "Birth year", text: $model.birthYear, unit: "", field: .birthYear, focus: $focus)
                if model.usesMetric {
                    NumberField(label: "Height", text: $model.heightCm, unit: "cm", field: .height, focus: $focus)
                } else {
                    HStack(spacing: Spacing.small) {
                        NumberField(label: "Height", text: $model.heightFeet, unit: "ft", field: .height, focus: $focus)
                        NumberField(label: "", text: $model.heightInches, unit: "in", field: .heightInches, focus: $focus)
                    }
                }
                NumberField(label: "Weight", text: $model.weight, unit: model.usesMetric ? "kg" : "lb", allowsDecimal: true, field: .weight, focus: $focus)
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Sex")
                FlowRow([FormulaSex.female, .male, .unspecified]) { sex in
                    ChoiceChip(title: sex.choiceName, isSelected: model.sex == sex) { model.sex = sex }
                }
                if model.sex == .unspecified {
                    Text("We'll use the midpoint and label the result an estimate.")
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                }
            }

            VStack(alignment: .leading, spacing: Spacing.medium) {
                Toggle(isOn: $model.knowsHeartRates.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                        Text("I know my heart rates")
                            .font(.headline)
                            .foregroundStyle(KestaColor.ink)
                        Text("Measured max and resting heart rate make your targets more accurate.")
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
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
                    : "Check your heart rates: max is usually 120–220 bpm and resting 30–100 bpm.")
            }
        }
    }
}

private struct ScheduleStep: View {
    @Bindable var model: OnboardingModel
    private let lengths = [20, 30, 45, 60, 90]
    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Days a week")
                HStack {
                    Text(model.daysPerWeek.formatted())
                        .font(.figure(.largeTitle))
                        .foregroundStyle(KestaColor.ink)
                        .contentTransition(.numericText(value: Double(model.daysPerWeek)))
                        .animation(.snappy, value: model.daysPerWeek)
                    Spacer()
                    Stepper("Days a week", value: $model.daysPerWeek, in: 2...6)
                        .labelsHidden()
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.small)
                .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Days you can train")
                WeekdayPicker(selection: $model.weekdays)
                Text(model.weekdays.count < model.daysPerWeek
                    ? "Leave at least \(model.daysPerWeek) days open, or train fewer days."
                    : "Tap a day to rule it out. We'll keep hard days apart.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Long workout day")
                let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }.filter(model.weekdays.contains)
                FlowRow([0] + order) { weekday in
                    ChoiceChip(
                        title: weekday == 0 ? "No preference" : "\(calendar.shortWeekdaySymbols[weekday - 1])",
                        isSelected: (model.longDay ?? 0) == weekday
                    ) { model.longDay = weekday == 0 ? nil : weekday }
                }
            }

            VStack(alignment: .leading, spacing: Spacing.small) {
                SectionTitle("Longest session that fits")
                FlowRow(lengths) { minutes in
                    ChoiceChip(title: "\(minutes) min", isSelected: model.maxSessionMinutes == minutes) { model.maxSessionMinutes = minutes }
                }
            }
        }
        .onChange(of: model.weekdays) { _, days in
            if let long = model.longDay, !days.contains(long) { model.longDay = nil }
        }
    }
}

private struct HealthStep: View {
    @Bindable var model: OnboardingModel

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
                    .padding(Spacing.large)
                    .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
                }
                .transition(.opacity)
            }

            Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .animation(.snappy, value: model.health.hasFlag)
    }
}

private struct HealthToggle: View {
    let title: LocalizedStringResource
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).foregroundStyle(KestaColor.ink)
        }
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
    let symbol: String
    let text: LocalizedStringResource

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: symbol)
                .foregroundStyle(KestaColor.ink)
                .accessibilityHidden(true)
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
        case .airBike: "fan"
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
