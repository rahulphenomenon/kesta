import SwiftUI

/// Settings → Improving Kesta: whether usage and crash reports are shared.
struct UsageSharingSection: View {
    let environment: AppEnvironment

    var body: some View {
        SettingsGroup("improving kesta", footer: "Which parts you use, and what went wrong in a crash. Never your heart rate, your health answers, your location or what you say to Kai.") {
            ToggleRow(title: "Share usage and crash reports", isOn: Binding {
                environment.sharesUsage
            } set: { on in
                environment.shareUsage(on)
            })
        }
    }
}
