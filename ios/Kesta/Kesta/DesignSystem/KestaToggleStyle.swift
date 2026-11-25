import SwiftUI

/// A switch in Kesta's terms: on is an ink track with a ground knob, off a raised track with a
/// faint knob. The label says what it controls; VoiceOver reads it as a switch.
struct KestaToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .kesta) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: Spacing.medium) {
                configuration.label
                Spacer(minLength: Spacing.small)
                Capsule()
                    .fill(configuration.isOn ? KestaColor.ink : KestaColor.raised)
                    .overlay(Capsule().strokeBorder(KestaColor.hairline, lineWidth: configuration.isOn ? 0 : 1))
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? KestaColor.ground : KestaColor.inkMuted)
                            .padding(Spacing.xSmall)
                    }
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == KestaToggleStyle {
    static var kesta: KestaToggleStyle { KestaToggleStyle() }
}
