import SwiftUI

// Kesta's design tokens. The world: a coach's track-side whiteboard, kept tidy.
// Enamel board ground, white writing panels, marker-black ink for what the athlete owns, coach
// blue for what the coach says and for every control, flat marker colours for effort.
// Colour values live in the asset catalog (light and dark), never in feature code.

/// Spacing scale. Feature code uses these instead of raw numbers.
enum Spacing {
    static let xxSmall: CGFloat = 2
    static let xSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xLarge: CGFloat = 24
    static let xxLarge: CGFloat = 32
}

/// Minimum touch target heights (ios/AGENTS.md, Accessibility).
enum HitTarget {
    static let standard: CGFloat = 44
    /// In-session controls, used mid-interval with a raised heart rate.
    static let session: CGFloat = 60
}

/// Semantic colours, backed by the asset catalog.
enum KestaColor {
    /// The board behind everything.
    static let ground = Color.boardGround
    /// Writing panels: list rows and grouped content.
    static let panel = Color.boardPanel
    /// Marker black: the athlete's own data and primary text.
    static let ink = Color.ink
    /// Faded ink: secondary text and quiet labels.
    static let inkMuted = Color.inkMuted
    static let hairline = Color.hairline
    /// Coach blue for text: everything the coach says.
    static let coach = Color.coachInk
    /// Coach blue for controls: the app tint and filled buttons, deep enough for white labels.
    static let tint = Color.accentColor

    static let positive = Color.statePositive
    static let caution = Color.stateCaution
    static let critical = Color.stateCritical
}

/// Type roles. All are system text styles, so they follow Dynamic Type.
extension Font {
    /// What the coach says, at reading size.
    static let coachLine = Font.title2.weight(.semibold)
    /// Interval notation numerals: condensed, bold, tabular. Columns never shift when digits change.
    static func notation(_ style: Font.TextStyle) -> Font {
        .system(style, weight: .bold).width(.condensed).monospacedDigit()
    }
}

/// Status tone for diagnostic rows. Always a glyph plus words, never colour alone.
enum StatusTone: Equatable {
    case positive
    case inProgress
    case caution
    case critical

    var symbol: String {
        switch self {
        case .positive: "checkmark.circle.fill"
        case .inProgress: "ellipsis.circle"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .positive: KestaColor.positive
        case .inProgress: KestaColor.inkMuted
        case .caution: KestaColor.caution
        case .critical: KestaColor.critical
        }
    }
}
