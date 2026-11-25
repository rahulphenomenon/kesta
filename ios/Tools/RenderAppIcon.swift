// Renders Kesta's app icon (light, dark and tinted) as 1024 × 1024 PNGs.
//
// The mark is a 4 × 4 session's interval profile, the shape of Kesta's signature session: an
// easy warm-up, four tall work reps with recoveries between, and a cool-down. Effort is bar
// height, in the app's grey ramp; one rep is in the signal colour, the way a live session marks
// the rep under way. Colours match DESIGN.md.
//
// Usage: swift ios/Tools/RenderAppIcon.swift <output-directory>

import AppKit
import SwiftUI

struct IconMark: View {
    let ground: Color
    let low: Color
    let high: Color
    let signal: Color

    /// (relative width, relative height, is work, is the marked rep)
    private let bars: [(CGFloat, CGFloat, Bool, Bool)] = [
        (1.3, 0.36, false, false),
        (1.0, 1.0, true, false), (0.7, 0.36, false, false),
        (1.0, 1.0, true, false), (0.7, 0.36, false, false),
        (1.0, 1.0, true, true), (0.7, 0.36, false, false),
        (1.0, 1.0, true, false),
        (1.1, 0.24, false, false),
    ]

    var body: some View {
        ZStack {
            ground
            HStack(alignment: .bottom, spacing: 18) {
                ForEach(bars.indices, id: \.self) { index in
                    let bar = bars[index]
                    RoundedRectangle(cornerRadius: 10)
                        .fill(bar.3 ? signal : (bar.2 ? high : low))
                        .frame(width: 62 * bar.0, height: 440 * bar.1)
                }
            }
            .frame(width: 760, height: 440, alignment: .bottom)
            .offset(y: 40)
        }
        .frame(width: 1024, height: 1024)
    }
}

func color(_ hex: UInt32) -> Color {
    Color(
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255
    )
}

@MainActor
func render(_ view: some View, to url: URL) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
}

@MainActor
func main() throws {
    let arguments = CommandLine.arguments
    guard arguments.count == 2 else {
        print("Usage: swift RenderAppIcon.swift <output-directory>")
        exit(1)
    }
    let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

    // Light: paper ground, grey ramp, signal rep.
    try render(IconMark(ground: color(0xF4F4F2), low: color(0xB9B9B4), high: color(0x111111), signal: color(0xF0441B)),
               to: output.appending(path: "AppIcon.png"))
    // Dark: near-black ground, light ramp.
    try render(IconMark(ground: color(0x0B0B0B), low: color(0x5A5A57), high: color(0xF2F2EF), signal: color(0xFF5B33)),
               to: output.appending(path: "AppIcon-Dark.png"))
    // Tinted: grayscale on black; the system applies the user's tint.
    try render(IconMark(ground: .black, low: color(0x6A6A6A), high: color(0xF2F2F2), signal: color(0xB0B0B0)),
               to: output.appending(path: "AppIcon-Tinted.png"))
    print("Wrote icons to \(output.path)")
}

try MainActor.assumeIsolated { try main() }
