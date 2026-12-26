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
    /// Brings back an account's plan, for someone who already uses Kesta. Offered under the first
    /// button, and hidden when `nil`.
    var onRestore: (() -> Void)?
    /// Leaves the current plan as it is, when this is changing the setup of one.
    var onKeep: (() -> Void)?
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
            } else if chat.prompt == .eventGoal {
                EventGoalComposer(chat: chat)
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
            } else if chat.canSkipIntro {
                QuietAction(title: "Skip the introduction", action: chat.hurry)
                    .padding(.bottom, Spacing.small)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        // The thread fades out under the answers instead of showing between them.
        .background(alignment: .top) {
            if chat.prompt != nil, chat.prompt != .eventGoal, numeric == nil {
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
        .animation(.chatFade, value: chat.canSkipIntro)
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: Spacing.xLarge)), removal: .opacity)
    }

    @ViewBuilder private func answers(for question: OnboardingQuestion) -> some View {
        let model = chat.model
        switch question {
        case .birthday:
            ChipAnswer([true, false], selected: chat.isRevisiting(question) ? model.hadBirthday : nil, isNumeric: false) { had in
                had ? "Yes" : "Not yet"
            } choose: { chat.choose(hadBirthday: $0) }
        case .goal:
            OptionList(TrainingGoal.allCases, selected: model.goal) { goal in
                (goal.choiceName, goal.choiceDetail)
            } choose: { chat.choose(goal: $0) }
        case .eventDate:
            EventDateAnswer(chat: chat)
        case .machines:
            MachinesAnswer(chat: chat)
        case .fitness:
            FitnessChoices(chat: chat)
        case .sex:
            // Nothing is chosen for the athlete, even when Apple Health knows: one tap answers.
            ChipAnswer([FormulaSex.female, .male, .unspecified], selected: chat.isRevisiting(question) ? model.sex : nil, isNumeric: false) { $0.choiceName } choose: { chat.choose(sex: $0) }
        case .knowsHeartRates:
            ChipAnswer([true, false], selected: chat.isRevisiting(question) ? model.knowsHeartRates : nil, isNumeric: false) { knows in
                knows ? "Yes, I know them" : "No"
            } choose: { chat.choose(knowsHeartRates: $0) }
        case .schedule:
            ScheduleAnswer(chat: chat)
        case .longestSession:
            ChipAnswer([20, 30, 45, 60, 90], selected: chat.isRevisiting(question) ? model.maxSessionMinutes : nil) { "\($0) min" } choose: { chat.choose(longestSession: $0) }
        case .longDay:
            LongDayAnswer(chat: chat)
        case .safety:
            SafetyAnswer(chat: chat)
        case .start, .tooYoung, .appleHealth, .eventGoal, .cloudCoaching, .finish, .cooperDistance, .mileTime, .labValue, .birthYear, .height, .weight, .heartRates:
            EmptyView()
        }
    }

    /// Whether `question` has choices above its action.
    private func hasChoices(_ question: OnboardingQuestion) -> Bool {
        switch question {
        case .start, .tooYoung, .appleHealth, .eventGoal, .cloudCoaching, .finish: false
        default: !question.isNumeric
        }
    }

    /// The action under the choices, pinned so it's always in reach.
    @ViewBuilder private func action(for question: OnboardingQuestion) -> some View {
        let model = chat.model
        switch question {
        case .start:
            VStack(spacing: Spacing.xSmall) {
                Button("Let's go", action: chat.begin)
                    .buttonStyle(.primary)
                if let onRestore {
                    QuietAction(title: "I already use Kesta", action: onRestore)
                }
            }
        case .tooYoung:
            // The one way on: a mistyped year.
            Button("Change my birth year", action: chat.changeBirthYear)
                .buttonStyle(.secondary)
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
            ActionPair {
                Button("Connect Apple Health", action: chat.connectHealth)
                    .buttonStyle(.primary)
                GlassAction(title: "Not now", action: chat.skipHealth)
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
        case .cloudCoaching:
            CloudCoachingButtons { chat.choose(cloudCoaching: $0) }
        case .finish:
            if chat.isChangingSetup {
                ActionPair {
                    Button("Start this block") { onStart(false) }
                        .buttonStyle(.primary)
                    if let onKeep {
                        GlassAction(title: "Keep my current plan", action: onKeep)
                    }
                }
            } else {
                ActionPair {
                    Button("Start training") { onStart(false) }
                        .buttonStyle(.primary)
                    GlassAction(title: "Edit plan") { onStart(true) }
                }
            }
        default:
            EmptyView()
        }
    }
}

extension OnboardingChat {
    /// Whether there's an earlier answer to show as chosen: `question` was answered in this
    /// conversation and is open again, or the last setup answered it.
    func isRevisiting(_ question: OnboardingQuestion) -> Bool {
        isChangingSetup || messages.contains { $0.answers == question }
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

/// A secondary action under the primary one, on system glass.
private struct GlassAction: View {
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .frame(maxWidth: .infinity, minHeight: Spacing.xxLarge + Spacing.small)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A quiet way past the main action, as plain text with a full touch target.
private struct QuietAction: View {
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
    }
}

/// The primary action with its glass alternative under it, in one glass container.
private struct ActionPair<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: Spacing.small) {
            VStack(spacing: Spacing.small) {
                content
            }
        }
    }
}

// MARK: - Choices

/// Short choices as quick replies, sent on tap. The current answer is marked when it's
/// changed later.
private struct ChipAnswer<Value: Hashable>: View {
    let values: [Value]
    let selected: Value?
    var isNumeric = true
    let title: (Value) -> LocalizedStringResource
    var spoken: ((Value) -> LocalizedStringResource)?
    let choose: (Value) -> Void

    init(_ values: [Value], selected: Value?, isNumeric: Bool = true, title: @escaping (Value) -> LocalizedStringResource, spoken: ((Value) -> LocalizedStringResource)? = nil, choose: @escaping (Value) -> Void) {
        self.values = values
        self.selected = selected
        self.isNumeric = isNumeric
        self.title = title
        self.spoken = spoken
        self.choose = choose
    }

    var body: some View {
        OnboardingReplies {
            ForEach(values, id: \.self) { value in
                OnboardingReply(title: title(value), isSelected: value == selected, isNumeric: isNumeric, accessibilityName: spoken?(value)) {
                    choose(value)
                }
            }
        }
    }
}

/// Choices that need a line of explanation: quick replies with a second line.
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
        OnboardingReplies {
            ForEach(values, id: \.self) { value in
                let (title, detail) = text(value)
                OnboardingReply(title: title, detail: detail, isSelected: value == selected) { choose(value) }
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

/// Every machine as a quick reply with its figure. Several can be picked; Done sends them.
private struct MachinesAnswer: View {
    let chat: OnboardingChat

    var body: some View {
        let modes = chat.model.modes
        OnboardingReplies {
            ForEach(CardioMode.allCases, id: \.self) { mode in
                OnboardingReply(title: mode.name, symbol: mode.symbol, isSelected: modes.contains(mode)) { chat.toggle(mode) }
            }
        }
    }
}

private struct FitnessChoices: View {
    let chat: OnboardingChat

    var body: some View {
        let model = chat.model
        var options: [FitnessAnswer] = [.notSure, .twelveMinuteRun, .oneAndHalfMile, .lab]
        // From Apple Health only when Health may have a VO2 max to use, and wasn't turned down.
        if chat.healthAvailable, chat.canChooseHealthFitness { options.insert(.appleHealth, at: 0) }
        return OnboardingReplies {
            ForEach(options, id: \.self) { option in
                OnboardingReply(title: option.choiceName, detail: detail(for: option), isSelected: chat.isRevisiting(.fitness) && model.fitnessAnswer == option) {
                    chat.choose(fitness: option)
                }
            }
        }
    }

    private func detail(for option: FitnessAnswer) -> LocalizedStringResource {
        switch option {
        case .appleHealth:
            if let vo2 = chat.model.healthVO2Max {
                return "\(vo2.value.formatted(.number.precision(.fractionLength(1)))) ml/kg/min, \(vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated)))"
            }
            return "Your latest VO2 max there"
        case .notSure: return "Kesta estimates it"
        case .twelveMinuteRun: return "How far you ran"
        case .oneAndHalfMile: return "Your best recent time"
        case .lab: return "A measured VO2 max"
        }
    }
}

/// Days a week on one stepper row, then which days are open as quick replies.
private struct ScheduleAnswer: View {
    let chat: OnboardingChat
    private let calendar = Calendar.current

    var body: some View {
        @Bindable var model = chat.model
        let tooFew = model.weekdays.count < model.daysPerWeek
        VStack(alignment: .trailing, spacing: Spacing.small) {
            CountStepper(label: "Training days a week", value: $model.daysPerWeek, range: 2...6, unit: "days a week")
            Text("Open days")
                .modifier(RowTitle())
                .padding(.top, Spacing.small)
            OnboardingReplies {
                ForEach(WeekdayPicker.weekOrder(calendar), id: \.self) { weekday in
                    let isOn = model.weekdays.contains(weekday)
                    OnboardingReply(title: "\(calendar.shortWeekdaySymbols[weekday - 1])", isSelected: isOn, showsCheck: false, accessibilityName: "\(calendar.weekdaySymbols[weekday - 1])") {
                        if isOn { model.weekdays.remove(weekday) } else { model.weekdays.insert(weekday) }
                    }
                }
            }
            Text(tooFew
                ? "Leave at least \(model.daysPerWeek) days open, or train fewer days."
                : "Tap a day to rule it out.")
                .font(.footnote)
                .foregroundStyle(tooFew ? KestaColor.ink : KestaColor.inkMuted)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .onChange(of: model.weekdays) { _, days in
            if let long = model.longDay, !days.contains(long) { model.longDay = nil }
        }
    }
}

/// A small muted title over a row of quick replies.
private struct RowTitle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.medium))
            .foregroundStyle(KestaColor.inkMuted)
            .padding(.trailing, Spacing.xSmall)
            .accessibilityAddTraits(.isHeader)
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

/// The safety check: each condition a quick reply to tap on, the doctor's clearance when one
/// is on, and what Kesta is not.
private struct SafetyAnswer: View {
    let chat: OnboardingChat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = chat.model
        VStack(alignment: .trailing, spacing: Spacing.medium) {
            OnboardingReplies {
                toggle("A heart condition", $model.health.heartCondition)
                toggle("Chest pain during exercise", $model.health.chestPain)
                toggle("Dizziness or fainting", $model.health.dizziness)
                toggle("A current injury", $model.health.injury)
                toggle("Pregnancy", $model.health.pregnancy)
                if model.health.hasFlag {
                    toggle("My doctor has cleared me for hard exercise", $model.health.clearedByDoctor)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .kesta, value: model.health.hasFlag)

            Text("Kesta isn't a medical device and doesn't give medical advice. Stop and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.")
                .font(.footnote)
                .foregroundStyle(KestaColor.inkMuted)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Spacing.xLarge)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func toggle(_ title: LocalizedStringResource, _ isOn: Binding<Bool>) -> some View {
        OnboardingReply(title: title, isSelected: isOn.wrappedValue) { isOn.wrappedValue.toggle() }
    }
}

// MARK: - Words

/// The event's goal in the athlete's own words, typed in the composer, with Skip above it.
private struct EventGoalComposer: View {
    let chat: OnboardingChat
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = chat.model
        let canSend = !model.eventGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .trailing, spacing: Spacing.small) {
            OnboardingReplies {
                OnboardingReply(title: "Skip", isSelected: false, showsCheck: false, accessibilityName: "Skip the event goal") {
                    chat.skipEventGoal()
                }
            }
            ChatComposer(canSend: canSend, onSend: chat.confirmEventGoal) {
                TextField(text: $model.eventGoal, prompt: Text("Half marathon under 2 hours").foregroundStyle(KestaColor.inkMuted), axis: .vertical) {
                    Text("The goal for the event")
                }
                .lineLimit(1...4)
                .font(.body)
                .foregroundStyle(KestaColor.ink)
                .submitLabel(.send)
                .textInputAutocapitalization(.sentences)
                .focused($focused)
                .padding(.vertical, Spacing.small)
                .onSubmit { if canSend { chat.confirmEventGoal() } }
                .onChange(of: model.eventGoal) { _, typed in
                    // Return sends, rather than starting a new line.
                    if typed.hasSuffix("\n") {
                        model.eventGoal = String(typed.dropLast())
                        if canSend { chat.confirmEventGoal() }
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .padding(.horizontal, Spacing.page)
        .padding(.vertical, Spacing.small)
        .onAppear { focused = true }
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
            TextField(text: spec.text, prompt: Text(spec.placeholder).foregroundStyle(KestaColor.inkMuted)) {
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
            return [Spec(text: $model.cooperDistance, placeholder: "Distance", unit: model.usesMiles ? "mi" : "m", field: .cooperDistance, allowsDecimal: model.usesMiles)]
        case .mileTime:
            return [Spec(text: $model.mileMinutes, placeholder: "Min", unit: "min", field: .mileMinutes), Spec(text: $model.mileSeconds, placeholder: "Sec", unit: "s", field: .mileSeconds)]
        case .labValue:
            return [Spec(text: $model.labValue, placeholder: "VO2 max", unit: "ml/kg/min", field: .labValue, allowsDecimal: true)]
        default:
            return []
        }
    }
}
