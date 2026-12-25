import SwiftUI
import TrainingKit

/// A session's shape that morphs into the next one when the session changes: bars slide,
/// widen and grow instead of cutting. Drawn like `StructureStrip` (width by time, height and
/// grey by effort), as one layer per effort level so each keeps its grey while it moves.
struct MorphingShape: View {
    let structure: SessionStructure
    /// How faint to draw it: 1 for a session to come, less for one already done.
    var emphasis: Double = 1
    /// False draws the bars flat on the baseline, so they can grow in.
    var grown = true

    var body: some View {
        let shape = SessionShape.bars(for: structure.steps, limit: MorphBars.slots)
        ZStack(alignment: .bottom) {
            ForEach(EffortLevel.allCases, id: \.self) { level in
                BarLayer(bars: MorphBars(shape: shape, level: level, grown: grown))
                    .fill(level.color)
            }
        }
        .opacity(emphasis)
        .accessibilityElement()
        .accessibilityLabel(Text(SessionCopy.spokenStructure(structure)))
    }
}

/// Bars for one effort level, as fractions of the frame: x, width and height per slot. Every
/// layer has the same number of slots, so any two sessions can interpolate.
nonisolated struct MorphBars: Equatable {
    static let slots = SessionShape.maximumBars
    var values: [Double]

    init(values: [Double]) {
        self.values = values
    }

    /// `shape` has at most `slots` bars (`SessionShape` joins neighbours past that); any beyond
    /// are left out rather than trusted.
    @MainActor init(shape: [SessionShape.Bar], level: EffortLevel, grown: Bool = true) {
        // Unused slots sit collapsed at the far end, so new steps grow in from the right.
        var values = [Double](repeating: 0, count: Self.slots * 3)
        for index in 0..<Self.slots {
            guard index < shape.count else {
                values[index * 3] = 1
                continue
            }
            let bar = shape[index]
            values[index * 3] = bar.start
            values[index * 3 + 1] = bar.width
            values[index * 3 + 2] = bar.effort == level && grown ? Double(level.profileHeight) : 0
        }
        self.values = values
    }
}

extension MorphBars: VectorArithmetic {
    static var zero: MorphBars { MorphBars(values: [Double](repeating: 0, count: slots * 3)) }

    static func + (lhs: MorphBars, rhs: MorphBars) -> MorphBars {
        MorphBars(values: zip(lhs.padded, rhs.padded).map(+))
    }

    static func - (lhs: MorphBars, rhs: MorphBars) -> MorphBars {
        MorphBars(values: zip(lhs.padded, rhs.padded).map(-))
    }

    mutating func scale(by rhs: Double) {
        values = padded.map { $0 * rhs }
    }

    var magnitudeSquared: Double { padded.reduce(0) { $0 + $1 * $1 } }

    private var padded: [Double] {
        values.count == Self.slots * 3 ? values : values + [Double](repeating: 0, count: Self.slots * 3 - values.count)
    }
}

/// One effort level's bars, with rounded tops and a small gap between neighbours.
nonisolated struct BarLayer: Shape {
    var bars: MorphBars

    var animatableData: MorphBars {
        get { bars }
        set { bars = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let gap: CGFloat = rect.height < 24 ? 1 : 2
        let values = bars.values
        for slot in 0..<(values.count / 3) {
            let height = CGFloat(values[slot * 3 + 2]) * rect.height
            let slotWidth = CGFloat(values[slot * 3 + 1]) * rect.width
            // Thin bars give up less to the gap, so half-minute reps stay visible.
            let width = slotWidth - min(gap, slotWidth * 0.35)
            guard height > 0.5, width > 0.5 else { continue }
            let x = CGFloat(values[slot * 3]) * rect.width
            let bar = CGRect(x: x, y: rect.maxY - height, width: width, height: height)
            let radius = min(rect.height > 40 ? 8 : 1.5, width / 2)
            path.addRoundedRect(in: bar, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: 0.5, bottomTrailing: 0.5, topTrailing: radius))
        }
        return path
    }
}

#Preview("Longest session") {
    MorphingShape(structure: SessionBuilder.ronnestad30_15(repsPerSet: 12))
        .frame(height: 120)
        .padding()
        .background(KestaColor.ground)
}

#Preview("Morph") {
    @Previewable @State var hard = true
    VStack(spacing: Spacing.xLarge) {
        MorphingShape(structure: hard ? SessionBuilder.norwegian4x4(reps: 4) : SessionBuilder.easyAerobic(minutes: 30))
            .frame(height: 120)
        Button("Switch") { withAnimation(.kesta) { hard.toggle() } }
            .buttonStyle(.secondary)
    }
    .padding()
    .background(KestaColor.ground)
}
