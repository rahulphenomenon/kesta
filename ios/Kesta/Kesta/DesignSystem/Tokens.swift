import SwiftUI

// Kesta's design tokens (DESIGN.md). Dark only: a near-black ground, warm white ink, a grey ramp
// for effort, and one signal colour for what is happening now. Numbers and labels are set in
// SF Mono, prose in SF Pro. Colour values live in the asset catalog, never in feature code.

/// Spacing scale. Feature code uses these instead of raw numbers.
enum Spacing {
    static let xxSmall: CGFloat = 2
    static let xSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xLarge: CGFloat = 24
    static let xxLarge: CGFloat = 32
    static let huge: CGFloat = 48
    /// Side margin for every screen.
    static let page: CGFloat = 20
}

/// Corner radii.
enum Radius {
    static let small: CGFloat = 8
    static let card: CGFloat = 16
}

/// Session shape heights (DESIGN.md, Session shape).
enum ShapeSize {
    /// A plan or session row.
    static let row: CGFloat = 20
    /// The width of a row's shape, so every row's shape lines up.
    static let rowWidth: CGFloat = 56
    /// Under a day in the week strip.
    static let week: CGFloat = 14
    /// Inside a card.
    static let card: CGFloat = 64
}

/// Minimum touch target heights (ios/AGENTS.md, Accessibility).
enum HitTarget {
    static let standard: CGFloat = 44
    /// Any control on the live screen, used mid-interval with a raised heart rate.
    static let session: CGFloat = 64
    /// The three live control tiles (Easier, Pause, Skip).
    static let sessionTile: CGFloat = 76
}

/// Semantic colours, backed by the asset catalog.
enum KestaColor {
    /// Behind everything.
    static let ground = Color.ground
    /// Raised content: cards, the receipt, grouped rows.
    static let surface = Color.surface
    /// Controls on a surface: chips, segmented tracks, pressed states.
    static let raised = Color.raised
    /// Primary text and the athlete's own numbers.
    static let ink = Color.ink
    /// Secondary text.
    static let inkMuted = Color.inkMuted
    /// Tertiary text, empty tracks and placeholders.
    static let inkFaint = Color.inkFaint
    static let hairline = Color.hairline
    /// What is happening now: the live rep, today, a change the coach just made. Used sparingly.
    static let signal = Color.signal
    /// Controls: ink, so buttons are black on light and white on dark.
    static let tint = Color.accentColor
}

/// Type roles. All scale with Dynamic Type.
extension Font {
    /// The one big number on a screen: the countdown, VO2 max, today's minutes. Light SF Mono at
    /// a fixed size. A static font can't read Dynamic Type, so views use `.displayFont(size:)`,
    /// which scales it; `relativeTo` is kept for existing call sites.
    static func display(size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .system(size: size, weight: .light, design: .monospaced)
    }

    /// Big numerals: a session's headline figure. Light SF Mono.
    static func figure(_ style: Font.TextStyle = .largeTitle, weight: Font.Weight = .light) -> Font {
        .system(style, design: .monospaced, weight: weight)
    }

    /// Numbers inline with text: durations, heart rates, dates. Tabular by design.
    static func numeral(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced, weight: weight)
    }

    /// Small mono labels under a value ("min", "avg bpm"). Lowercase, like the values they sit under.
    static let unit = Font.system(.caption, design: .monospaced)
}

/// Motion. One spring for state changes, one fade for content swaps. Both are skipped with
/// Reduce Motion by the views that use them.
extension Animation {
    static let kesta = Animation.spring(duration: 0.4, bounce: 0.1)
    static let kestaFade = Animation.easeOut(duration: 0.2)
}

/// The display font, scaled with Dynamic Type like `style`, and capped so the one big number
/// grows with the text around it without leaving its line.
private struct DisplayFont: ViewModifier {
    let size: CGFloat
    let maxScale: CGFloat
    @ScaledMetric private var scale: CGFloat

    init(size: CGFloat, relativeTo style: Font.TextStyle, maxScale: CGFloat) {
        self.size = size
        self.maxScale = maxScale
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: style)
    }

    func body(content: Content) -> some View {
        content.font(.display(size: size * min(scale, maxScale)))
    }
}

extension View {
    /// The one big number's font (`Font.display`), scaled with Dynamic Type up to `maxScale`.
    func displayFont(size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle, maxScale: CGFloat = 1.3) -> some View {
        modifier(DisplayFont(size: size, relativeTo: style, maxScale: maxScale))
    }

    /// A raised card on the ground.
    func card(padding: CGFloat = Spacing.large) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
    }

    /// The side margin every screen uses.
    func screenPadding() -> some View {
        padding(.horizontal, Spacing.page)
    }
}

/// A value with a small unit label beneath it: "24:00 / min".
struct Stat: View {
    let value: String
    let unit: LocalizedStringResource
    var style: Font.TextStyle = .title2

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text(value)
                .font(.numeral(style))
                .foregroundStyle(KestaColor.ink)
                .contentTransition(.numericText())
            Text(unit)
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A row of stats that becomes a column when it doesn't fit, at large text sizes.
struct StatRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Spacing.xLarge) {
                content
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: Spacing.medium) {
                content
            }
        }
    }
}

/// The primary action: a full-width floating coral capsule on signal-tinted Liquid Glass, with
/// ground text, the one accent. One per screen. The glass is interactive, so it lights and flexes
/// under the finger.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? KestaColor.ground : KestaColor.inkMuted)
            .multilineTextAlignment(.center)
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.large)
            .frame(maxWidth: .infinity, minHeight: 56)
            // A solid coral body keeps the label crisp over any content scrolling behind; the
            // interactive glass gives it the system's lift, rim light and press response.
            .background(isEnabled ? KestaColor.signal : KestaColor.raised, in: .capsule)
            .contentShape(.capsule)
            .glassEffect(isEnabled ? .regular.tint(KestaColor.signal).interactive() : .regular, in: .capsule)
            // Button labels stop growing at AX1, so they stay inside their capsule.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A secondary action: a capsule of plain interactive Liquid Glass with ink text.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(KestaColor.ink)
            .multilineTextAlignment(.center)
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.large)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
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
        case .positive: KestaColor.ink
        case .inProgress: KestaColor.inkMuted
        case .caution, .critical: KestaColor.signal
        }
    }
}
