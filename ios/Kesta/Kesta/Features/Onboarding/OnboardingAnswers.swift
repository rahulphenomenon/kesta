import SwiftUI
import TrainingKit

/// The bottom of the onboarding thread: whatever answers Kai's question. Chips for a short
/// choice, cards where a choice needs more words, the composer's field for numbers, and the
/// one action that moves on. Empty while Kai is writing.
struct OnboardingAnswerPanel: View {
    let chat: OnboardingChat
    /// The most height the answers may take before they scroll, so the thread stays in view.
    let maxHeight: CGFloat
    /// Saves the plan. `true` carries on in the Coach tab to change it.
    let onStart: (_ editing: Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The numeric question in play. The composer stays up from one number to the next, even
    /// while Kai writes in between, so the keyboard doesn't drop and come back.
    private var numeric: OnboardingQuestion? {
        if let prompt = chat.prompt, prompt.isNumeric { return prompt }
        if let asking = chat.asking, asking.isNumeric { return asking }
        return nil
    }

    var body: some View {
        ZStack {
            if let numeric {
                NumberComposer(chat: chat, question: numeric, isReady: chat.prompt == numeric)
                    .transition(transition)
            } else if let prompt = chat.prompt {
                // The choices scroll when they're tall; the action under them never does.
                VStack(spacing: Spacing.small) {
                    if hasChoices(prompt) {
                        CappedScroll(maxHeight: maxHeight) {
                            answers(for: prompt)
                                .padding(.horizontal, Spacing.page)
                                .padding(.vertical, Spacing.small)
                        }
                    }
                    action(for: prompt)
                        .padding(.horizontal, Spacing.page)
                }
                .padding(.bottom, Spacing.small)
                .id(prompt)
                .transition(transition)
            }
        }
        .frame(maxWidth: .infinity)
        // The thread fades out under the answers instead of showing between them.
        .background(alignment: .top) {
            if chat.prompt != nil, numeric == nil {
                VStack(spacing: 0) {
                    LinearGradient(colors: [KestaColor.ground.opacity(0), KestaColor.ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: Spacing.large)
                    KestaColor.ground
                }
                .padding(.top, -Spacing.large)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? .chatFade : .kesta, value: chat.prompt)
        .animation(reduceMotion ? .chatFade : .kesta, value: numeric)
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: Spacing.xLarge)), removal: .opacity)
    }

    @ViewBuilder private func answers(for question: OnboardingQuestion) -> some View {
        let model = chat.model
        switch question {
        case .goal:
            OptionList(TrainingGoal.allCases, selected: model.goal) { goal in
                (goal.choiceName, goal.choiceDetail)
            } choose: { chat.choose(goal: $0) }
        case .eventDate:
            EventDateAnswer(chat: chat)
        case .machines:
            MachinesAnswer(chat: chat)
        case .sessionsPerWeek:
            ChipAnswer(Array(0...7), selected: chat.isRevisiting(question) ? model.sessionsPerWeek : nil, columns: 4) { count in
                count == 0 ? "None" : "\(count)"
            } spoken: { count in
                count == 0 ? "None" : count == 1 ? "1 session" : "\(count) sessions"
            } choose: { chat.choose(sessionsPerWeek: $0) }
        case .sessionLength:
            ChipAnswer([15, 20, 30, 45, 60, 90], selected: chat.isRevisiting(question) ? model.typicalMinutes : nil, columns: 3) { "\($0) min" } choose: { chat.choose(sessionLength: $0) }
        case .usualEffort:
            OptionList(UsualEffort.allCases, selected: model.usualEffort) { effort in
                (effort.choiceName, effort.choiceDetail)
            } choose: { chat.choose(effort: $0) }
        case .fitness:
            FitnessChoices(chat: chat)
        case .sex:
            ChipAnswer([FormulaSex.female, .male, .unspecified], selected: model.sex, isNumeric: false) { $0.choiceName } choose: { chat.choose(sex: $0) }
        case .knowsHeartRates:
            ChipAnswer([true, false], selected: chat.isRevisiting(question) ? model.knowsHeartRates : nil, isNumeric: false) { knows in
                knows ? "Yes, I know them" : "No"
            } choose: { chat.choose(knowsHeartRates: $0) }
        case .schedule:
            ScheduleAnswer(chat: chat)
        case .longestSession:
            ChipAnswer([20, 30, 45, 60, 90], selected: chat.isRevisiting(question) ? model.maxSessionMinutes : nil, columns: 3) { "\($0) min" } choose: { chat.choose(longestSession: $0) }
        case .longDay:
            LongDayAnswer(chat: chat)
        case .safety:
            SafetyAnswer(chat: chat)
        case .start, .appleHealth, .coaching, .finish, .cooperDistance, .mileTime, .labValue, .birthYear, .height, .weight, .heartRates:
            EmptyView()
        }
    }

    /// Whether `question` has choices above its action.
    private func hasChoices(_ question: OnboardingQuestion) -> Bool {
        switch question {
        case .start, .appleHealth, .coaching, .finish: false
        default: !question.isNumeric
        }
    }

    /// The action under the choices, pinned so it's always in reach.
    @ViewBuilder private func action(for question: OnboardingQuestion) -> some View {
        let model = chat.model
        switch question {
        case .start:
            Button("Let's go", action: chat.begin)
                .buttonStyle(.primary)
        case .eventDate:
            Button("Done", action: chat.confirmEventDate)
                .buttonStyle(.primary)
        case .machines:
            Button(action: chat.confirmMachines) {
                Text(model.modes.isEmpty ? "Pick at least one" : "Done")
            }
            .buttonStyle(.primary)
            .disabled(model.modes.isEmpty)
        case .appleHealth:
            VStack(spacing: Spacing.xSmall) {
                Button("Connect Apple Health", action: chat.connectHealth)
                    .buttonStyle(.primary)
                QuietButton(title: "Not now", action: chat.skipHealth)
            }
        case .schedule:
            Button("Done", action: chat.confirmSchedule)
                .buttonStyle(.primary)
                .disabled(model.weekdays.count < model.daysPerWeek)
        case .safety:
            Button(action: chat.confirmSafety) {
                Text(model.health.hasFlag ? "Done" : "None of these apply")
            }
            .buttonStyle(.primary)
        case .coaching:
            VStack(spacing: Spacing.small) {
                Button("Allow and build my plan") { chat.chooseCoaching(cloud: true) }
                    .buttonStyle(.primary)
                Button("Keep it on this iPhone") { chat.chooseCoaching(cloud: false) }
                    .buttonStyle(.secondary)
            }
        case .finish:
            VStack(spacing: Spacing.small) {
                Button("Start training") { onStart(false) }
                    .buttonStyle(.primary)
                Button("Edit plan") { onStart(true) }
                    .buttonStyle(.secondary)
            }
        default:
            EmptyView()
        }
    }
}

extension OnboardingChat {
    /// Whether `question` was answered before and is open again, so its answer shows as chosen.
    func isRevisiting(_ question: OnboardingQuestion) -> Bool {
        messages.contains { $0.answers == question }
    }
}

// MARK: - Containers

/// Its content at its own height, up to `maxHeight`, then scrolling.
private struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat?

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .frame(height: contentHeight.map { min($0, maxHeight) })
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators((contentHeight ?? 0) > maxHeight ? .automatic : .hidden)
    }
}

/// A plain text button under the main one, for the way past a question.
private struct QuietButton: View {
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(KestaColor.inkMuted)
                .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A card that holds a few related controls, with Done under it.
private struct AnswerCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            content
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KestaColor.surface, in: .rect(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous))
    }
}

// MARK: - Choices

/// Short choices as chips, sent on tap. The current answer is marked when it's changed later.
private struct ChipAnswer<Value: Hashable>: View {
    let values: [Value]
    let selected: Value?
    var isNumeric = true
    /// Lays the chips out in this many even columns, for short numbers; otherwise they wrap.
    var columns: Int?
    let title: (Value) -> LocalizedStringResource
    var spoken: ((Value) -> LocalizedStringResource)?
    let choose: (Value) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ values: [Value], selected: Value?, isNumeric: Bool = true, columns: Int? = nil, title: @escaping (Value) -> LocalizedStringResource, spoken: ((Value) -> LocalizedStringResource)? = nil, choose: @escaping (Value) -> Void) {
        self.values = values
        self.selected = selected
        self.isNumeric = isNumeric
        self.columns = columns
        self.title = title
        self.spoken = spoken
        self.choose = choose
    }

    var body: some View {
        if let columns {
            let count = dynamicTypeSize.isAccessibilitySize ? max(columns / 2, 1) : columns
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.small), count: count), spacing: Spacing.small) {
                ForEach(values, id: \.self) { chip($0, fillsWidth: true) }
            }
        } else {
            // Quick replies, on the athlete's side like the answer they become.
            FlowRow(values, alignment: .trailing) { chip($0, fillsWidth: false) }
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func chip(_ value: Value, fillsWidth: Bool) -> some View {
        ChoiceChip(title: title(value), isSelected: value == selected, isNumeric: isNumeric, accessibilityName: spoken?(value), fillsWidth: fillsWidth) {
            choose(value)
        }
    }
}

/// Choices that need a line of explanation, as a short stack of cards.
private struct OptionList<Value: Hashable>: View {
    let values: [Value]
    let selected: Value?
    let text: (Value) -> (LocalizedStringResource, LocalizedStringResource?)
    let choose: (Value) -> Void

    init(_ values: [Value], selected: Value?, text: @escaping (Value) -> (LocalizedStringResource, LocalizedStringResource?), choose: @escaping (Value) -> Void) {
        self.values = values
        self.selected = selected
        self.text = text
        self.choose = choose
    }

    var body: some View {
        VStack(spacing: Spacing.small) {
            ForEach(values, id: \.self) { value in
                let (title, detail) = text(value)
                SelectionCard(title: title, detail: detail, isSelected: value == selected) { choose(value) }
            }
        }
    }
}

// MARK: - Specific answers

private struct EventDateAnswer: View {
    let chat: OnboardingChat
    private let calendar = Calendar.current

    var body: some View {
        let model = chat.model
        let earliest = calendar.date(byAdding: .weekOfYear, value: 2, to: .now) ?? .now
        let latest = calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
        let suggested = calendar.date(byAdding: .weekOfYear, value: 10, to: .now) ?? .now
        VStack(spacing: Spacing.medium) {
            DatePicker(selection: Binding(get: { model.eventDate ?? suggested }, set: { model.eventDate = $0 }), in: earliest...latest, displayedComponents: .date) {
                Text("Event date")
                    .foregroundStyle(KestaColor.ink)
            }
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: HitTarget.standard + Spacing.small)
            .background(KestaColor.surface, in: .rect(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous))
        }
        .onAppear { if model.eventDate == nil { model.eventDate = suggested } }
    }
}

/// Every machine as a chip with its figure. Several can be picked; Done sends them.
private struct MachinesAnswer: View {
    let chat: OnboardingChat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let modes = chat.model.modes
        VStack(spacing: Spacing.medium) {
            FlowLayout(spacing: Spacing.small) {
                ForEach(CardioMode.allCases, id: \.self) { mode in
                    let isOn = modes.contains(mode)
                    Button { chat.toggle(mode) } label: {
                        Label {
                            Text(mode.name)
                        } icon: {
                            Image(systemName: isOn ? "checkmark" : mode.symbol)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isOn ? KestaColor.ground : KestaColor.ink)
                        .padding(.horizontal, Spacing.large)
                        .frame(minHeight: HitTarget.standard)
                        .background(isOn ? KestaColor.ink : KestaColor.raised, in: .capsule)
                        .contentShape(.capsule)
                        .animation(reduceMotion ? nil : .kesta, value: isOn)
                    }
                    .buttonStyle(PressableStyle())
                    .sensoryFeedback(.selection, trigger: isOn)
                    .accessibilityLabel(Text(mode.name))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct FitnessChoices: View {
    let chat: OnboardingChat

    var body: some View {
        let model = chat.model
        var options: [FitnessAnswer] = [.notSure, .twelveMinuteRun, .oneAndHalfMile, .lab]
        // From Apple Health only when Health has a VO2 max to use.
        if chat.healthAvailable, chat.canChooseHealthFitness { options.insert(.appleHealth, at: 0) }
        return VStack(spacing: Spacing.small) {
            ForEach(options, id: \.self) { option in
                SelectionCard(title: option.choiceName, detail: detail(for: option), isSelected: chat.isRevisiting(.fitness) && model.fitnessAnswer == option) {
                    chat.choose(fitness: option)
                }
                .disabled(option == .appleHealth && !chat.canChooseHealthFitness)
            }
        }
    }

    private func detail(for option: FitnessAnswer) -> LocalizedStringResource {
        switch option {
        case .appleHealth:
            if let vo2 = chat.model.healthVO2Max {
                return "\(vo2.value.formatted(.number.precision(.fractionLength(1)))) ml/kg/min, recorded \(vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated)))."
            }
            if !chat.canChooseHealthFitness { return "No VO2 max in Apple Health, or it isn't shared with Kesta." }
            return "Uses the latest VO2 max in Apple Health."
        case .notSure: return "Kesta estimates it from your answers."
        case .twelveMinuteRun: return "How far you ran in 12 minutes."
        case .oneAndHalfMile: return "Your best recent time."
        case .lab: return "A VO2 max measured in a lab."
        }
    }
}

/// Days a week and which days are open, in one card.
private struct ScheduleAnswer: View {
    let chat: OnboardingChat

    var body: some View {
        @Bindable var model = chat.model
        let tooFew = model.weekdays.count < model.daysPerWeek
        VStack(spacing: Spacing.medium) {
            AnswerCard {
                CountStepper(label: "Training days a week", value: $model.daysPerWeek, range: 2...6, unit: "days a week")
                    .background(KestaColor.raised, in: .rect(cornerRadius: Radius.card))
                VStack(alignment: .leading, spacing: Spacing.small) {
                    SectionTitle("Which days are open")
                    WeekdayPicker(selection: $model.weekdays)
                    Text(tooFew
                        ? "Leave at least \(model.daysPerWeek) days open, or train fewer days."
                        : "Tap a day to rule it out.")
                        .font(.footnote)
                        .foregroundStyle(tooFew ? KestaColor.ink : KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
        }
        .onChange(of: model.weekdays) { _, days in
            if let long = model.longDay, !days.contains(long) { model.longDay = nil }
        }
    }
}

private struct LongDayAnswer: View {
    let chat: OnboardingChat
    private let calendar = Calendar.current

    var body: some View {
        let model = chat.model
        let order = WeekdayPicker.weekOrder(calendar).filter(model.weekdays.contains)
        ChipAnswer([0] + order, selected: chat.isRevisiting(.longDay) ? (model.longDay ?? 0) : nil, isNumeric: false) { weekday in
            weekday == 0 ? "Any day" : "\(calendar.shortWeekdaySymbols[weekday - 1])"
        } spoken: { weekday in
            weekday == 0 ? "Any day" : "\(calendar.weekdaySymbols[weekday - 1])"
        } choose: { weekday in
            chat.choose(longDay: weekday == 0 ? nil : weekday)
        }
    }
}

/// The safety check: compact switches in a card, the doctor's clearance when one is on, and
/// what Kesta is not.
private struct SafetyAnswer: View {
    let chat: OnboardingChat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = chat.model
        VStack(spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: 0) {
                SafetyToggle(title: "A heart condition", isOn: $model.health.heartCondition)
                Divider().overlay(KestaColor.hairline)
                SafetyToggle(title: "Chest pain during exercise", isOn: $model.health.chestPain)
                Divider().overlay(KestaColor.hairline)
                SafetyToggle(title: "Dizziness or fainting", isOn: $model.health.dizziness)
                Divider().overlay(KestaColor.hairline)
                SafetyToggle(title: "A current injury", isOn: $model.health.injury)
                Divider().overlay(KestaColor.hairline)
                SafetyToggle(title: "Pregnancy", isOn: $model.health.pregnancy)
                if model.health.hasFlag {
                    Divider().overlay(KestaColor.hairline)
                    SafetyToggle(title: "My doctor has cleared me for hard exercise", isOn: $model.health.clearedByDoctor)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Spacing.large)
            .background(KestaColor.surface, in: .rect(cornerRadius: ChatMetrics.bubbleRadius, style: .continuous))
            .animation(reduceMotion ? nil : .kesta, value: model.health.hasFlag)

            Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SafetyToggle: View {
    let title: LocalizedStringResource
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.kesta)
        .padding(.vertical, Spacing.small)
        .frame(minHeight: HitTarget.standard + Spacing.xSmall)
    }
}

// MARK: - Numbers

/// The composer's field for typed numbers, with the number pad. Two fields where an answer has
/// two parts (feet and inches, minutes and seconds, max and resting). The fields keep their
/// place from one question to the next, so the keyboard stays up through the basics.
private struct NumberComposer: View {
    let chat: OnboardingChat
    let question: OnboardingQuestion
    /// Kai has finished asking: the answer can be sent.
    let isReady: Bool
    @FocusState private var focus: Slot?

    private enum Slot: Hashable {
        case first
        case second
    }

    private struct Spec {
        let text: Binding<String>
        let placeholder: LocalizedStringResource
        let unit: LocalizedStringResource
        let field: InputField
        var allowsDecimal = false
    }

    var body: some View {
        let specs = specs
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let hint = chat.hint(for: question) {
                Label {
                    Text(hint)
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .font(.footnote)
                .foregroundStyle(KestaColor.ink)
                .padding(.horizontal, Spacing.large)
                .transition(.opacity)
            }
            ChatComposer(canSend: isReady && chat.canSubmit(question), onSend: send) {
                HStack(spacing: Spacing.large) {
                    if let first = specs.first { slot(first, .first) }
                    if specs.count > 1 { slot(specs[1], .second) }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.small)
        .animation(.kestaFade, value: chat.hint(for: question) == nil)
        .onChange(of: isReady, initial: true) { _, ready in
            if ready, focus == nil { focus = .first }
        }
    }

    private func slot(_ spec: Spec, _ slot: Slot) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
            TextField(text: spec.text, prompt: Text(spec.placeholder).foregroundStyle(KestaColor.inkFaint)) {
                Text(spec.placeholder)
            }
            .keyboardType(spec.allowsDecimal ? .decimalPad : .numberPad)
            .font(.numeral(.title3))
            .foregroundStyle(KestaColor.ink)
            .focused($focus, equals: slot)
            .onChange(of: spec.text.wrappedValue) { _, typed in
                let cleaned = spec.field.sanitized(typed, allowsDecimal: spec.allowsDecimal)
                if cleaned != typed { spec.text.wrappedValue = cleaned }
            }
            Text(spec.unit)
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.small)
        .contentShape(.rect)
        .onTapGesture { focus = slot }
    }

    private func send() {
        chat.submit(question)
    }

    private var specs: [Spec] {
        @Bindable var model = chat.model
        let metric = model.usesMetric
        switch question {
        case .birthYear:
            return [Spec(text: $model.birthYear, placeholder: "Year of birth", unit: "", field: .birthYear)]
        case .height:
            return metric
                ? [Spec(text: $model.heightCm, placeholder: "Height", unit: "cm", field: .height)]
                : [Spec(text: $model.heightFeet, placeholder: "Feet", unit: "ft", field: .height), Spec(text: $model.heightInches, placeholder: "Inches", unit: "in", field: .heightInches)]
        case .weight:
            return [Spec(text: $model.weight, placeholder: "Weight", unit: metric ? "kg" : "lb", field: .weight, allowsDecimal: true)]
        case .heartRates:
            return [Spec(text: $model.hrMax, placeholder: "Max", unit: "bpm max", field: .hrMax), Spec(text: $model.hrRest, placeholder: "Resting", unit: "bpm rest", field: .hrRest)]
        case .cooperDistance:
            return [Spec(text: $model.cooperDistance, placeholder: "Distance", unit: metric ? "m" : "mi", field: .cooperDistance, allowsDecimal: !metric)]
        case .mileTime:
            return [Spec(text: $model.mileMinutes, placeholder: "Min", unit: "min", field: .mileMinutes), Spec(text: $model.mileSeconds, placeholder: "Sec", unit: "s", field: .mileSeconds)]
        case .labValue:
            return [Spec(text: $model.labValue, placeholder: "VO2 max", unit: "ml/kg/min", field: .labValue, allowsDecimal: true)]
        default:
            return []
        }
    }
}
