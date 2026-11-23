import SwiftUI
import TrainingKit

/// A session's interval profile: each step is a block as wide as its duration and as tall as
/// its effort, in that effort's marker colour. Height carries effort too, so the shape reads
/// without colour. Kesta's signature graphic.
struct StructureStrip: View {
    let structure: SessionStructure
    /// Draws the profile in from left to right on appear, like a coach drawing on the board.
    var animated = false
    /// A faint track shows the full effort scale behind the blocks, so an easy session reads as
    /// low rather than as empty space.
    var showsTrack = true
    @State private var progress: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Canvas { context, size in
            let steps = structure.steps.filter { $0.seconds > 0 }
            let total = CGFloat(steps.map(\.seconds).reduce(0, +))
            guard total > 0 else { return }
            let gap: CGFloat = 2
            let usable = size.width - gap * CGFloat(max(steps.count - 1, 0))
            var x: CGFloat = 0
            for step in steps {
                let width = max(usable * CGFloat(step.seconds) / total, 1.5)
                let height = size.height * step.effort.profileHeight
                let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(2, width / 2)), with: .color(step.effort.color))
                x += width + gap
            }
        }
        // The draw-in is a mask that grows from the leading edge, so it animates smoothly.
        .mask(alignment: .leading) {
            Rectangle().scaleEffect(x: progress, anchor: .leading)
        }
        .background {
            if showsTrack {
                RoundedRectangle(cornerRadius: 4).fill(KestaColor.ground)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(SessionCopy.spokenStructure(structure)))
        .onAppear {
            guard animated, !reduceMotion else { return }
            progress = 0
            withAnimation(.easeOut(duration: 1.1).delay(0.15)) { progress = 1 }
        }
    }
}

#Preview("Profiles") {
    VStack(spacing: Spacing.xLarge) {
        StructureStrip(structure: SessionBuilder.norwegian4x4(reps: 4)).frame(height: 36)
        StructureStrip(structure: SessionBuilder.shortIntervals(reps: 10, sets: 2)).frame(height: 36)
        StructureStrip(structure: SessionBuilder.easyAerobic(minutes: 30)).frame(height: 36)
    }
    .padding()
    .background(KestaColor.panel)
}
