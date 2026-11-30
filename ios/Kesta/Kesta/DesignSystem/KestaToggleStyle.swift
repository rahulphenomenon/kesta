import SwiftUI

/// A switch in Kesta's terms: the system switch, on in the signal colour. The label says what it
/// controls; VoiceOver reads it as a switch.
struct KestaToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(KestaColor.signal)
            .sensoryFeedback(.selection, trigger: configuration.isOn)
    }
}

extension ToggleStyle where Self == KestaToggleStyle {
    static var kesta: KestaToggleStyle { KestaToggleStyle() }
}
