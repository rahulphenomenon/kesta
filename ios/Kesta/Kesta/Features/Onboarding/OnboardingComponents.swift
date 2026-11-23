import SwiftUI

/// The frame every onboarding question shares: the question, why we ask, the answer, and one
/// action pinned to the bottom on glass.
struct StepScaffold<Content: View>: View {
    let title: LocalizedStringResource
    let why: LocalizedStringResource
    let actionTitle: LocalizedStringResource
    let canContinue: Bool
    let onContinue: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(title)
                        .font(.title.weight(.bold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(why)
                        .font(.body)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, Spacing.large)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.xLarge)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KestaColor.ground)

        .safeAreaBar(edge: .bottom) {
            PrimaryActionButton(title: actionTitle, isEnabled: canContinue, action: onContinue)
        }
    }
}

/// The one primary action of a screen, on glass in the bottom bar.
struct PrimaryActionButton: View {
    let title: LocalizedStringResource
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(!isEnabled)
        .padding(.horizontal, Spacing.large)
        .padding(.bottom, Spacing.small)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The thin progress line in the navigation bar.
struct StepProgress: View {
    let value: Double

    var body: some View {
        ProgressView(value: value)
            .progressViewStyle(.linear)
            .tint(KestaColor.tint)
            .frame(width: 140)
            .animation(.snappy, value: value)
            .accessibilityLabel(Text("Question progress"))
            .accessibilityValue(Text(value.formatted(.percent.precision(.fractionLength(0)))))
    }
}

/// A large tappable answer: a symbol, a title, an optional detail, and a check when chosen.
struct SelectionCard: View {
    var symbol: String?
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    let isSelected: Bool
    var allowsMultiple = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Spacing.medium) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(isSelected ? KestaColor.tint : KestaColor.inkMuted)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(title)
                        .font(.headline)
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
                    .foregroundStyle(isSelected ? KestaColor.tint : KestaColor.hairline)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
            .background(KestaColor.panel, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isSelected ? KestaColor.tint : KestaColor.hairline, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect(cornerRadius: 16))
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? Color.white : KestaColor.ink)
                .padding(.horizontal, Spacing.large)
                .frame(minHeight: HitTarget.standard)
                .background(isSelected ? KestaColor.tint : KestaColor.panel, in: .capsule)
                .overlay { Capsule().strokeBorder(isSelected ? .clear : KestaColor.hairline, lineWidth: 1) }
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Seven day toggles, Monday first.
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private let calendar = Calendar.current

    var body: some View {
        // The user's own week order, matching the week on Today.
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: Spacing.small) {
            ForEach(order, id: \.self) { weekday in
                let isOn = selection.contains(weekday)
                Button {
                    if isOn { selection.remove(weekday) } else { selection.insert(weekday) }
                } label: {
                    Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                        .font(.headline)
                        .foregroundStyle(isOn ? Color.white : KestaColor.ink)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.standard)
                        .background(isOn ? KestaColor.tint : KestaColor.panel, in: .circle)
                        .overlay { Circle().strokeBorder(isOn ? .clear : KestaColor.hairline, lineWidth: 1) }
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.selection, trigger: isOn)
                .accessibilityLabel(Text(calendar.weekdaySymbols[weekday - 1]))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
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

/// A labelled number field on a panel, with its unit. Tapping anywhere on the row focuses it.
struct NumberField: View {
    let label: LocalizedStringResource
    @Binding var text: String
    let unit: LocalizedStringResource
    var allowsDecimal = false
    let field: InputField
    var focus: FocusState<InputField?>.Binding

    var body: some View {
        let isFocused = focus.wrappedValue == field
        HStack(spacing: Spacing.small) {
            // The field fills the row, so a tap anywhere on it lands in the field itself. The
            // label is drawn over the field's empty leading side and lets taps through.
            TextField(text: $text, prompt: Text(verbatim: "–")) { Text(label) }
                .keyboardType(allowsDecimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .font(.notation(.title3))
                .foregroundStyle(KestaColor.ink)
                .focused(focus, equals: field)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(alignment: .leading) {
                    Text(label)
                        .foregroundStyle(KestaColor.ink)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            Text(unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .padding(.horizontal, Spacing.large)
        .background(KestaColor.panel, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isFocused ? KestaColor.tint : KestaColor.hairline, lineWidth: isFocused ? 2 : 1)
        }
        .contentShape(.rect(cornerRadius: 16))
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

/// Press feedback: a quick, subtle scale on press-in.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    /// Number pads have no return key, so give them a Done button that clears focus.
    func keyboardDoneButton(_ focus: FocusState<InputField?>.Binding) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus.wrappedValue = nil }
            }
        }
    }
}
