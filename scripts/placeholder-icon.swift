// Draws the placeholder app icon: the SF Symbol "doc.on.clipboard" in white on a blue
// gradient, 1024x1024, opaque (App Store icons must not have an alpha channel).
// Usage: swift scripts/placeholder-icon.swift <out.png>
// Temporary until a designed icon replaces ios/ and macos/AirClipboard/Assets.xcassets/AppIcon.appiconset
// (macOS sizes: sips -z N N AppIcon.png --out icon_SxS@Kx.png).
import AppKit

let size = 1024
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

let top = CGColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1)
let bottom = CGColor(srgbRed: 0.0, green: 0.30, blue: 0.80, alpha: 1)
let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])

let config = NSImage.SymbolConfiguration(pointSize: 560, weight: .regular)
  .applying(.init(paletteColors: [.white]))
guard let symbol = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)?
  .withSymbolConfiguration(config) else { fatalError("SF Symbol doc.on.clipboard not found") }
let rect = CGRect(x: (CGFloat(size) - symbol.size.width) / 2, y: (CGFloat(size) - symbol.size.height) / 2,
                  width: symbol.size.width, height: symbol.size.height)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
symbol.draw(in: rect)

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
