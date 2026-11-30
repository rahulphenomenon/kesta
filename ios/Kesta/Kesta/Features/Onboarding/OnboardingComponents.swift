import SwiftUI
import TrainingKit

// Answer controls shared by onboarding's composer cards, editing the plan and fitness tests.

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
    /// Stretches to the width it's offered, for chips laid out in a grid.
    var fillsWidth = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isNumeric ? .numeral(.subheadline, weight: .medium) : .subheadline.weight(.medium))
                .foregroundStyle(isSelected ? KestaColor.ground : KestaColor.ink)
                .padding(.horizontal, Spacing.large)
                .frame(minWidth: HitTarget.standard, maxWidth: fillsWidth ? .infinity : nil, minHeight: HitTarget.standard)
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

    /// Digits only (plus one decimal separator where allowed), capped to the field's length,
    /// so pasted or over-long input can't produce a value nobody meant.
    func sanitized(_ typed: String, allowsDecimal: Bool) -> String {
        var result = ""
        var hasSeparator = false
        for character in typed where result.count < maxLength {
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
            let cleaned = field.sanitized(typed, allowsDecimal: allowsDecimal)
            if cleaned != typed { text = cleaned }
        }
        .animation(.easeOut(duration: 0.15), value: isFocused)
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

/// A small heading over a group of answers.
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

/// Lays out chips in rows that wrap.
struct FlowRow<Item: Hashable, Content: View>: View {
    let items: [Item]
    var alignment: HorizontalAlignment = .leading
    let content: (Item) -> Content

    init(_ items: [Item], alignment: HorizontalAlignment = .leading, @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.alignment = alignment
        self.content = content
    }

    var body: some View {
        FlowLayout(spacing: Spacing.small, alignment: alignment) {
            ForEach(items, id: \.self) { content($0) }
        }
    }
}

/// Wraps its subviews into rows, each row lined up on the leading or the trailing edge.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var alignment: HorizontalAlignment = .leading

    private func rows(for subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            // Its ideal size, wrapping onto more lines only when that's wider than the row.
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((index, size))
            x += size.width + spacing
        }
        return rows
    }

    private func rowWidth(_ row: [(index: Int, size: CGSize)]) -> CGFloat {
        row.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(row.count - 1, 0))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(for: subviews, width: width)
        let heights = rows.map { $0.map(\.size.height).max() ?? 0 }
        let widest = rows.map(rowWidth).max() ?? 0
        return CGSize(width: min(widest, width), height: heights.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = alignment == .trailing ? bounds.maxX - rowWidth(row) : bounds.minX
            let height = row.map(\.size.height).max() ?? 0
            for item in row {
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height + spacing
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

/// A quick reply in the thread: a glass capsule on the athlete's side, like iMessage's
/// suggestions. Single choices send on tap; in a multiple choice a chosen reply shows a check
/// and fills with ink.
struct OnboardingReply: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    /// A figure before the title, swapped for a check once chosen.
    var symbol: String?
    var isSelected = false
    /// Numbers are set in mono; words in sans.
    var isNumeric = false
    /// A chosen reply shows a check. Off where the fill alone reads clearly, like days.
    var showsCheck = true
    var accessibilityName: LocalizedStringResource?
    let action: () -> Void

    var body: some View {
        if isSelected {
            button.buttonStyle(.glassProminent).tint(KestaColor.ink)
        } else {
            button.buttonStyle(.glass)
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: Spacing.small) {
                if (isSelected && showsCheck) || symbol != nil {
                    Image(systemName: isSelected && showsCheck ? "checkmark" : symbol ?? "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(isNumeric ? .numeral(.body, weight: .medium) : .body.weight(.medium))
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(isSelected ? KestaColor.ground.opacity(0.7) : KestaColor.inkMuted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isSelected ? KestaColor.ground : KestaColor.ink)
            .padding(.horizontal, Spacing.xxSmall)
            .padding(.vertical, detail == nil ? 0 : Spacing.xxSmall)
            .frame(minWidth: Spacing.medium, minHeight: Spacing.xxLarge - Spacing.xSmall)
        }
        .buttonBorderShape(detail == nil ? .capsule : .roundedRectangle(radius: ChatMetrics.bubbleRadius))
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(accessibilityName.map { Text($0) } ?? Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Quick replies wrapped into right-aligned rows, sharing one glass container.
struct OnboardingReplies<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: Spacing.small) {
            FlowLayout(spacing: Spacing.small, alignment: .trailing) {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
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
        CountStepper(label: "Days a week", value: $count, range: 2...6, unit: "days a week")
        WeekdayPicker(selection: $days)
        HStack { ChoiceChip(title: "30′", isSelected: true) {}; ChoiceChip(title: "45′", isSelected: false) {} }
        SelectionCard(title: "Get fitter", detail: "Raise your cardio fitness.", isSelected: true) {}
    }
    .padding()
    .background(KestaColor.ground)
}
