import SwiftUI
import TrainingKit

/// A session's interval profile: each step is a bar as wide as its duration and as tall as its
/// effort, in a grey that darkens with effort. Height carries effort, so it reads without colour.
struct StructureStrip: View {
    let steps: [SessionStep]
    /// During a session: the step under way, drawn in the signal colour, with the steps before
    /// it faded.
    var current: Int?
    /// How far through the current step, 0...1, for the live position marker.
    var currentProgress: Double = 0

    init(structure: SessionStructure, current: Int? = nil, currentProgress: Double = 0) {
        steps = structure.steps.filter { $0.seconds > 0 || $0.endsByAthlete }
        self.current = current
        self.currentProgress = currentProgress
    }

    init(steps: [SessionStep], current: Int?, currentProgress: Double) {
        self.steps = steps
        self.current = current
        self.currentProgress = currentProgress
    }

    var body: some View {
        Canvas { context, size in
            // A step the athlete ends has no set time; draw it as ten minutes.
            let widths = steps.map { CGFloat($0.endsByAthlete ? 600 : $0.seconds) }
            let total = widths.reduce(0, +)
            guard total > 0 else { return }
            let hero = size.height > 40
            // A hero shape with only a few steps is drawn in minute bars, so a long steady block
            // reads as time passing rather than as one flat slab.
            let ticked = hero && steps.count <= 4
            let wanted: CGFloat = ticked ? 8 : (steps.count > 40 || size.height < 24 ? 1 : 2)
            // In a small space with many steps, gaps would push the session off the edge: the
            // bars then touch, and the shape still ends where the session does.
            let crowded = wanted * CGFloat(max(steps.count - 1, 0)) > size.width / 3
            let gap: CGFloat = crowded ? 0 : wanted
            let usable = size.width - gap * CGFloat(max(steps.count - 1, 0))
            // About one bar a minute, never thinner than 5 pt.
            let tickSeconds = max(60, (total / max(usable / 7, 1) / 60).rounded(.up) * 60)
            var x: CGFloat = 0
            for (index, step) in steps.enumerated() {
                let width = max(usable * widths[index] / total, crowded ? 0 : 1)
                let height = size.height * step.effort.profileHeight
                var color = step.effort.color
                if let current {
                    if index == current {
                        color = KestaColor.signal
                    } else if index < current {
                        color = KestaColor.inkFaint.opacity(0.4)
                    }
                }
                let shading: GraphicsContext.Shading = hero
                    ? .linearGradient(Gradient(colors: [color, color.opacity(0.72)]), startPoint: CGPoint(x: 0, y: size.height - height), endPoint: CGPoint(x: 0, y: size.height))
                    : .color(color)
                // Rounded tops, square feet: the shape stands on its baseline.
                let bars: [CGRect]
                if ticked {
                    let count = max(1, Int((widths[index] / tickSeconds).rounded()))
                    let tickGap: CGFloat = 2
                    let tickWidth = (width - tickGap * CGFloat(count - 1)) / CGFloat(count)
                    bars = (0..<count).map { CGRect(x: x + CGFloat($0) * (tickWidth + tickGap), y: size.height - height, width: tickWidth, height: height) }
                } else {
                    bars = [CGRect(x: x, y: size.height - height, width: width, height: height)]
                }
                for bar in bars {
                    let radius = min(hero ? 8 : 1.5, bar.width / 2)
                    context.fill(Path(roundedRect: bar, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: hero ? 1.5 : 0.5, bottomTrailing: hero ? 1.5 : 0.5, topTrailing: radius)), with: shading)
                }
                if index == current {
                    let marker = CGRect(x: x + width * currentProgress - 0.75, y: 0, width: 1.5, height: size.height)
                    context.fill(Path(marker), with: .color(KestaColor.ink))
                }
                x += width + gap
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(SessionCopy.spokenStructure(SessionStructure(steps.map { .step($0) }))))
    }
}

#Preview("Profiles") {
    VStack(spacing: Spacing.xLarge) {
        StructureStrip(structure: SessionBuilder.norwegian4x4(reps: 4)).frame(height: 40)
        StructureStrip(structure: SessionBuilder.shortIntervals(reps: 10, sets: 2)).frame(height: 40)
        StructureStrip(structure: SessionBuilder.easyAerobic(minutes: 30)).frame(height: 40)
        StructureStrip(structure: SessionBuilder.norwegian4x4(reps: 4), current: 6, currentProgress: 0.4).frame(height: 40)
    }
    .padding()
    .background(KestaColor.ground)
}
