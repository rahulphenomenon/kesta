import SwiftUI

/// Receipt paper (DESIGN.md, Components): a surface torn in a zigzag along the bottom, with
/// optionally rounded top corners.
nonisolated struct ReceiptPaper: Shape {
    /// How far the teeth cut into the paper. Pad content by this much at the bottom.
    static let toothDepth: CGFloat = 6
    static let toothWidth: CGFloat = 12

    var topRadius: CGFloat = 0

    /// The small receipt on Today: rounded top corners.
    static var receipt: ReceiptPaper { ReceiptPaper(topRadius: 8) }

    func path(in rect: CGRect) -> Path {
        Path { path in
            let radius = min(topRadius, rect.width / 2, rect.height / 2)
            let bottom = rect.maxY - Self.toothDepth
            path.move(to: CGPoint(x: rect.minX, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            // Whole teeth across the width, so both corners end at the same height.
            let teeth = max(Int((rect.width / Self.toothWidth).rounded()), 1)
            let step = rect.width / CGFloat(teeth)
            for tooth in 0..<teeth {
                let right = rect.maxX - CGFloat(tooth) * step
                path.addLine(to: CGPoint(x: right - step / 2, y: rect.maxY))
                path.addLine(to: CGPoint(x: right - step, y: bottom))
            }
            path.closeSubpath()
        }
    }
}
