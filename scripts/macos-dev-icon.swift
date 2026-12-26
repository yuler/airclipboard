// Overlays an amber "DEV" ribbon onto a 1024x1024 source app icon PNG.
// Usage: swift scripts/macos-dev-icon.swift <src.png> <out.png>
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else {
    fputs("Usage: swift scripts/macos-dev-icon.swift <src.png> <out.png>\n", stderr)
    exit(1)
}

let srcURL = URL(fileURLWithPath: args[0])
let outURL = URL(fileURLWithPath: args[1])

guard let srcImage = NSImage(contentsOf: srcURL) else {
    fputs("error: failed to load source icon: \(srcURL.path)\n", stderr)
    exit(1)
}

let size = 1024
let canvas = NSRect(x: 0, y: 0, width: size, height: size)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("error: failed to allocate bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("error: failed to create graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = ctx

// Draw base icon
srcImage.draw(in: canvas, from: .zero, operation: .copy, fraction: 1.0)

// Draw amber DEV banner near the bottom (inside macOS squircle safe area)
let bannerRect = NSRect(x: 112, y: 120, width: 800, height: 220)
let bannerPath = NSBezierPath(roundedRect: bannerRect, xRadius: 56, yRadius: 56)

// Subtle dark shadow behind banner for contrast
let shadow = NSShadow()
shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.35)
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 22
shadow.set()

NSColor(srgbRed: 0.96, green: 0.68, blue: 0.12, alpha: 0.98).setFill()
bannerPath.fill()

// Clear shadow before stroke & text
NSShadow().set()
NSColor(srgbRed: 0.45, green: 0.25, blue: 0.0, alpha: 0.55).setStroke()
bannerPath.lineWidth = 10
bannerPath.stroke()

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 148, weight: .black),
    .foregroundColor: NSColor(srgbRed: 0.12, green: 0.08, blue: 0.02, alpha: 1.0),
    .paragraphStyle: paragraph,
    .kern: 12.0,
]
let label = NSAttributedString(string: "DEV", attributes: attrs)
let textSize = label.size()
let textRect = NSRect(
    x: bannerRect.minX,
    y: bannerRect.minY + (bannerRect.height - textSize.height) / 2.0 - 4.0,
    width: bannerRect.width,
    height: textSize.height
)
label.draw(in: textRect)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("error: failed to encode PNG\n", stderr)
    exit(1)
}
do {
    try png.write(to: outURL)
} catch {
    fputs("error: failed to write \(outURL.path): \(error)\n", stderr)
    exit(1)
}
