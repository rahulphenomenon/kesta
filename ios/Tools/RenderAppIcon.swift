// Renders Kesta's app icon (light, dark and tinted) as 1024 × 1024 PNGs.
//
// The mark is "4×4" in interval notation, the Norwegian 4 × 4 session that anchors Kesta's
// VO2 max training, with a coach's marker underline in Very hard red. Colours match the
// DesignSystem tokens in Assets.xcassets.
//
// Usage: swift ios/Tools/RenderAppIcon.swift <output-directory>

import AppKit
import SwiftUI

struct IconMark: View {
    let ground: Color
    let ink: Color
    let marker: Color

    var body: some View {
        ZStack {
            ground
            // Text centred on the canvas; the stroke sits just under the numerals' baseline.
            Text("4×4")
                .font(Font(NSFont.systemFont(ofSize: 460, weight: .black, width: .condensed)))
                .tracking(-6)
                .foregroundStyle(ink)
                .offset(y: -34)
            Capsule()
                .fill(marker)
                .frame(width: 500, height: 60)
                .rotationEffect(.degrees(-2.5))
                .offset(y: 196)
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

    // Light: enamel board, marker-black ink.
    try render(IconMark(ground: color(0xEDF0F2), ink: color(0x14181D), marker: color(0xCC2237)),
               to: output.appending(path: "AppIcon.png"))
    // Dark: slate board, white ink.
    try render(IconMark(ground: color(0x1A1F24), ink: color(0xEEF1F4), marker: color(0xFF5A6C)),
               to: output.appending(path: "AppIcon-Dark.png"))
    // Tinted: grayscale on black; the system applies the user's tint.
    try render(IconMark(ground: .black, ink: color(0xF2F2F2), marker: color(0x9A9A9A)),
               to: output.appending(path: "AppIcon-Tinted.png"))
    print("Wrote icons to \(output.path)")
}

try MainActor.assumeIsolated { try main() }
