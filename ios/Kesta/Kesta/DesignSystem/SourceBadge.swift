import CoachKit
import SwiftUI

/// Says which path produced an AI output: on this iPhone, in the cloud, or Kesta's built-in rules.
/// Every coach output carries one (ios/AGENTS.md, AI calls). The source is written in ink and
/// underlined in its own colour, the way a coach marks where a note came from.
struct SourceBadge: View {
    let source: CoachSource

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .imageScale(.small)
            Text(title)
                .foregroundStyle(KestaColor.ink)
                .markerUnderline(tint)
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.spokenDescription(of: source)))
    }

    /// The VoiceOver description of a source, also used in announcements.
    static func spokenDescription(of source: CoachSource) -> LocalizedStringResource {
        switch source {
        case .onDevice: "Answered on this iPhone"
        case .cloud(let model): "Answered in the cloud by \(model)"
        case .rules: "Answered by Kesta's built-in rules, without AI"
        }
    }

    private var title: LocalizedStringResource {
        switch source {
        case .onDevice: "On device"
        case .cloud: "Cloud"
        case .rules: "Built-in rules"
        }
    }

    private var symbol: String {
        switch source {
        case .onDevice: "iphone"
        case .cloud: "cloud"
        case .rules: "list.bullet.rectangle"
        }
    }

    private var tint: Color {
        switch source {
        case .onDevice: KestaColor.ink
        case .cloud: KestaColor.coach
        case .rules: KestaColor.inkMuted
        }
    }
}

#Preview("Sources") {
    VStack(alignment: .leading, spacing: Spacing.large) {
        SourceBadge(source: .onDevice)
        SourceBadge(source: .cloud(model: "gemini-3.5-flash-lite"))
        SourceBadge(source: .rules)
    }
    .padding()
    .background(KestaColor.ground)
}

#Preview("Sources, AX5, dark") {
    VStack(alignment: .leading, spacing: Spacing.large) {
        SourceBadge(source: .onDevice)
        SourceBadge(source: .cloud(model: "gemini-3.5-flash-lite"))
        SourceBadge(source: .rules)
    }
    .padding()
    .background(KestaColor.ground)
    .environment(\.dynamicTypeSize, .accessibility5)
    .preferredColorScheme(.dark)
}
