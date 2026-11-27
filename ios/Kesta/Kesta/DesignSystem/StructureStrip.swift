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
            let gap: CGFloat = steps.count > 40 || size.height < 24 ? 1 : 2
            let usable = size.width - gap * CGFloat(max(steps.count - 1, 0))
            var x: CGFloat = 0
            for (index, step) in steps.enumerated() {
                let width = max(usable * widths[index] / total, 1)
                let height = size.height * step.effort.profileHeight
                let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
                var color = step.effort.color
                if let current {
                    if index == current {
                        color = KestaColor.signal
                    } else if index < current {
                        color = KestaColor.inkFaint.opacity(0.4)
                    }
                }
                // Rounded tops, square feet: the shape stands on its baseline.
                let radius = min(size.height > 40 ? 3 : 1.5, width / 2)
                context.fill(Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: radius, bottomLeading: 0.5, bottomTrailing: 0.5, topTrailing: radius)), with: .color(color))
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
