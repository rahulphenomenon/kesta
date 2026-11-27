import SwiftUI

/// The frame every onboarding question shares: the question, why we ask, the answer, and the
/// action pinned to the bottom. Some steps add a quieter second action under it.
struct StepScaffold<Content: View>: View {
    let title: LocalizedStringResource
    let why: LocalizedStringResource?
    let actionTitle: LocalizedStringResource
    let canContinue: Bool
    let onContinue: () -> Void
    var secondaryTitle: LocalizedStringResource?
    var onSecondary: (() -> Void)?
    @ViewBuilder let content: Content
    @State private var appeared = false
    /// While a number field is being typed in, the keyboard's Next and Done take over and the
    /// action steps aside, so it never covers the field.
    @State private var editing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(title)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let why {
                        Text(why)
                            .font(.body)
                            .foregroundStyle(KestaColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                // The answers rise in just after the question, so each step arrives in order.
                content
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : Spacing.large)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.xLarge)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KestaColor.ground)
        .onAppear {
            guard !appeared else { return }
            withAnimation(reduceMotion ? nil : .kesta.delay(0.12)) { appeared = true }
        }
        .onPreferenceChange(EditingFieldKey.self) { value in
            withAnimation(reduceMotion ? nil : .kestaFade) { editing = value }
        }
        .safeAreaBar(edge: .bottom) {
            if !editing {
            VStack(spacing: 0) {
                PrimaryActionButton(title: actionTitle, isEnabled: canContinue, action: onContinue)
                if let secondaryTitle, let onSecondary {
                    Button(action: onSecondary) {
                        Text(secondaryTitle)
                            .font(.headline)
                            .foregroundStyle(KestaColor.inkMuted)
                            .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, Spacing.page)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            }
            .transition(.opacity)
            }
        }
    }
}

/// Whether a number field on the step has focus.
struct EditingFieldKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The one primary action of a screen, pinned to the bottom.
struct PrimaryActionButton: View {
    let title: LocalizedStringResource
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(.primary)
        .disabled(!isEnabled)
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.small)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Where you are in the questions: one short bar per question, like the steps of a session.
/// Answered questions are ink, the current one is the signal colour, the rest are hairlines.
struct StepProgress: View {
    let current: Int
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(color(for: index))
                    .frame(width: index == current ? Spacing.xLarge : Spacing.medium, height: Spacing.xSmall)
            }
        }
        .animation(reduceMotion ? nil : .kesta, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Question \(current + 1) of \(total)"))
    }

    private func color(for index: Int) -> Color {
        if index == current { return KestaColor.signal }
        return index < current ? KestaColor.ink : KestaColor.hairline
    }
}

/// A large tappable answer: a title, an optional detail, and a check when chosen.
struct SelectionCard: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    let isSelected: Bool
    var allowsMultiple = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(KestaColor.ink)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.small)
                Image(systemName: indicator)
                    .font(.title3)
                    .foregroundStyle(isSelected ? KestaColor.ink : KestaColor.inkFaint)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : isSelected)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(isSelected ? KestaColor.ink : .clear, lineWidth: 1.5)
            }
            .contentShape(.rect(cornerRadius: Radius.card))
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var indicator: String {
        if allowsMultiple { return isSelected ? "checkmark.square.fill" : "square" }
        return isSelected ? "checkmark.circle.fill" : "circle"
    }
}

/// A compact capsule choice, for short values like session length.
struct ChoiceChip: View {
    let title: LocalizedStringResource
    let isSelected: Bool
    /// Numbers and short labels are set in mono; words in sans.
    var isNumeric = true
    var accessibilityName: LocalizedStringResource?
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isNumeric ? .numeral(.subheadline, weight: .medium) : .subheadline.weight(.medium))
                .foregroundStyle(isSelected ? KestaColor.ground : KestaColor.ink)
                .padding(.horizontal, Spacing.large)
                .frame(minWidth: HitTarget.standard, minHeight: HitTarget.standard)
                .background(isSelected ? KestaColor.ink : KestaColor.raised, in: .capsule)
                .contentShape(.capsule)
                .animation(reduceMotion ? nil : .kesta, value: isSelected)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(accessibilityName.map { Text($0) } ?? Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A count with a big mono figure and round minus and plus buttons on a card.
struct CountStepper: View {
    let label: LocalizedStringResource
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: LocalizedStringResource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(value.formatted())
                    .font(.figure(.largeTitle))
                    .foregroundStyle(KestaColor.ink)
                    .contentTransition(.numericText(value: Double(value)))
                    .animation(reduceMotion ? nil : .kesta, value: value)
                Text(unit)
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .accessibilityHidden(true)
            Spacer(minLength: Spacing.small)
            HStack(spacing: Spacing.medium) {
                RoundButton(symbol: "minus", isEnabled: value > range.lowerBound) { value -= 1 }
                RoundButton(symbol: "plus", isEnabled: value < range.upperBound) { value += 1 }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.medium)
        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text("\(value)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }

    private struct RoundButton: View {
        let symbol: String
        let isEnabled: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.headline)
                    .foregroundStyle(isEnabled ? KestaColor.ink : KestaColor.inkFaint)
                    .frame(width: HitTarget.standard + Spacing.xSmall, height: HitTarget.standard + Spacing.xSmall)
                    .background(KestaColor.raised, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(PressableStyle())
            .disabled(!isEnabled)
        }
    }
}

/// Seven day toggles in the user's own week order. Open days are ink on a card; a day you rule
/// out is struck through and fades to an outline.
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private let calendar = Calendar.current
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let order = Self.weekOrder(calendar)
        HStack(spacing: Spacing.xSmall) {
            ForEach(order, id: \.self) { weekday in
                let isOn = selection.contains(weekday)
                Button {
                    if isOn { selection.remove(weekday) } else { selection.insert(weekday) }
                } label: {
                    Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                        .font(.numeral(.headline, weight: .medium))
                        .foregroundStyle(isOn ? KestaColor.ink : KestaColor.inkFaint)
                        .strikethrough(!isOn, color: KestaColor.inkFaint)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.standard + Spacing.small)
                        .background(isOn ? KestaColor.raised : .clear, in: .rect(cornerRadius: Radius.small))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .strokeBorder(isOn ? KestaColor.inkMuted : KestaColor.hairline, lineWidth: 1)
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(PressableStyle())
                .animation(reduceMotion ? nil : .kesta, value: isOn)
                .sensoryFeedback(.selection, trigger: isOn)
                .accessibilityLabel(Text(calendar.weekdaySymbols[weekday - 1]))
                .accessibilityValue(isOn ? Text("Open") : Text("Ruled out"))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        // Single letters never need to grow past the tile.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Weekdays (1 = Sunday) in the order this calendar starts its week.
    static func weekOrder(_ calendar: Calendar) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }
}

/// Every number input in onboarding. One screen-level focus state drives them all, so focus
/// moves cleanly from field to field.
enum InputField: Hashable {
    case cooperDistance, mileMinutes, mileSeconds, labValue
    case birthYear, height, heightInches, weight, hrMax, hrRest

    /// The most characters a plausible answer needs, decimal separator included.
    var maxLength: Int {
        switch self {
        case .mileMinutes, .mileSeconds, .heightInches: 2
        case .height, .hrMax, .hrRest: 3
        case .birthYear, .labValue: 4
        case .cooperDistance, .weight: 5
        }
    }
}

/// A labelled number field on a card, with its unit. Tapping anywhere on the row focuses it.
struct NumberField: View {
    let label: LocalizedStringResource
    @Binding var text: String
    let unit: LocalizedStringResource
    var allowsDecimal = false
    let field: InputField
    var focus: FocusState<InputField?>.Binding
    /// What VoiceOver says when the visible label is shorter or empty.
    var spokenLabel: LocalizedStringResource?

    var body: some View {
        let isFocused = focus.wrappedValue == field
        HStack(spacing: Spacing.small) {
            // The field fills the row, so a tap anywhere on it lands in the field itself. The
            // label is drawn over the field's empty leading side and lets taps through.
            TextField(text: $text, prompt: Text(verbatim: "–").foregroundStyle(KestaColor.inkFaint)) { Text(spokenLabel ?? label) }
                .keyboardType(allowsDecimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .font(.numeral(.title3))
                .foregroundStyle(KestaColor.ink)
                .focused(focus, equals: field)
                .modifier(KeyboardNextBar(field: field, focus: focus))
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(alignment: .leading) {
                    Text(label)
                        .foregroundStyle(KestaColor.ink)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            Text(unit)
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.horizontal, Spacing.large)
        .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(isFocused ? KestaColor.ink : .clear, lineWidth: 1.5)
        }
        .contentShape(.rect(cornerRadius: Radius.card))
        .preference(key: EditingFieldKey.self, value: isFocused)
        // The padding and the unit sit outside the field; a tap there focuses it too.
        .onTapGesture { focus.wrappedValue = field }
        .onChange(of: text) { _, typed in
            let cleaned = sanitized(typed)
            if cleaned != typed { text = cleaned }
        }
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    /// Digits only (plus one decimal separator where allowed), capped to the field's length,
    /// so pasted or over-long input can't produce a value nobody meant.
    private func sanitized(_ typed: String) -> String {
        var result = ""
        var hasSeparator = false
        for character in typed where result.count < field.maxLength {
            if character.isASCII, character.isNumber {
                result.append(character)
            } else if allowsDecimal, !hasSeparator, character == "." || character == "," {
                hasSeparator = true
                result.append(character)
            }
        }
        return result
    }
}

extension EnvironmentValues {
    /// The number fields on the current step, in order, for the bar above the number pad.
    @Entry var inputOrder: [InputField] = []
}

/// Number pads have no return key, so a bar above the keyboard moves to the next field, or
/// closes the keyboard after the last one.
private struct KeyboardNextBar: ViewModifier {
    let field: InputField
    var focus: FocusState<InputField?>.Binding
    @Environment(\.inputOrder) private var order

    func body(content: Content) -> some View {
        let next = order.firstIndex(of: field).flatMap { $0 + 1 < order.count ? order[$0 + 1] : nil }
        content.toolbar {
            if focus.wrappedValue == field {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        focus.wrappedValue = next
                    } label: {
                        next == nil ? Text("Done") : Text("Next")
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

/// Press feedback: a quick, subtle scale on press-in.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

#Preview("Pieces") {
    @Previewable @State var count = 3
    @Previewable @State var days: Set<Int> = [2, 3, 4, 6]
    VStack(alignment: .leading, spacing: Spacing.xLarge) {
        StepProgress(current: 2, total: 8)
        CountStepper(label: "Days a week", value: $count, range: 2...6, unit: "days a week")
        WeekdayPicker(selection: $days)
        HStack { ChoiceChip(title: "30′", isSelected: true) {}; ChoiceChip(title: "45′", isSelected: false) {} }
        SelectionCard(title: "Get fitter", detail: "Raise your cardio fitness.", isSelected: true) {}
    }
    .padding()
    .background(KestaColor.ground)
}
