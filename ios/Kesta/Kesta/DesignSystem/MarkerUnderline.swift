import SwiftUI

/// Kesta's signature mark: the flat stroke a coach draws under the one word that matters.
/// Used once per view, on the thing the reader should take away. Decorative, so hidden from
/// VoiceOver; the underlined text carries the meaning.
struct MarkerUnderline: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        content
            .padding(.bottom, Spacing.xSmall)
            .background(alignment: .bottomLeading) {
                Capsule()
                    .fill(color)
                    .frame(height: 3)
                    // A marker stroke is never perfectly level.
                    .rotationEffect(.degrees(-0.8), anchor: .leading)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func markerUnderline(_ color: Color) -> some View {
        modifier(MarkerUnderline(color: color))
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.large) {
        Text("On device").font(.subheadline.weight(.semibold)).markerUnderline(KestaColor.ink)
        Text("Cloud").font(.subheadline.weight(.semibold)).markerUnderline(KestaColor.coach)
        Text("4 × 4′ hard").font(.notation(.title)).markerUnderline(Color.effortHard)
    }
    .padding()
    .background(KestaColor.ground)
}
