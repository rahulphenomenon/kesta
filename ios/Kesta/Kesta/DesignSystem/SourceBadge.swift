import CoachKit
import SwiftUI

/// Says which path produced an AI output: on this iPhone, in the cloud, or Kesta's built-in rules.
/// Every coach output carries one (ios/AGENTS.md, AI calls). The model's version is a detail for
/// System check, not for the athlete.
struct SourceBadge: View {
    let source: CoachSource

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
        .labelStyle(.titleAndIcon)
        .font(.numeral(.caption))
        .foregroundStyle(KestaColor.inkMuted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.spokenDescription(of: source)))
    }

    /// The VoiceOver description of a source, also used in announcements.
    static func spokenDescription(of source: CoachSource) -> LocalizedStringResource {
        switch source {
        case .onDevice: "Written on this iPhone"
        case .cloud: "Written in the cloud by Google Gemini"
        case .rules: "Written by Kesta's built-in rules, without AI"
        }
    }

    private var title: LocalizedStringResource {
        switch source {
        case .onDevice: "on device"
        case .cloud: "cloud"
        case .rules: "built-in rules"
        }
    }

    private var symbol: String {
        switch source {
        case .onDevice: "iphone"
        case .cloud: "cloud"
        case .rules: "list.bullet"
        }
    }
}

#Preview("Sources") {
    VStack(alignment: .leading, spacing: Spacing.large) {
        SourceBadge(source: .onDevice)
        SourceBadge(source: .cloud(model: "gemini-4-hydrogen"))
        SourceBadge(source: .rules)
    }
    .padding()
    .background(KestaColor.ground)
}
