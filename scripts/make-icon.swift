// Renders Roadrunner's app icon to a 1024×1024 PNG.
//
// Usage: swift scripts/make-icon.swift <output.png>
//
// `scripts/make-icon.sh` runs this, then turns the PNG into AppIcon.icns.
// The artwork matches the app: a night-sky squircle with an ember horizon,
// a gauge arc, and the SF Symbol "bird.fill" with speed streaks behind it.

import AppKit

/// The output canvas size in pixels; the largest size macOS asks for.
let canvas = 1024

// `CommandLine.arguments[0]` is the script itself, so the path is at index 1.
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.png>\n".utf8))
    exit(1)
}
let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])

/// Makes an sRGB colour from 0–255 components.
///
/// - Parameters:
///   - r: Red.
///   - g: Green.
///   - b: Blue.
///   - a: Opacity, 0 to 1.
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// Draw into a bitmap of exactly `canvas` pixels. Drawing into an `NSImage`
// would follow the screen's scale factor and could produce 2048 px on Retina.
// `!` force-unwrap: these initialisers only fail for impossible arguments.
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

// Apple's macOS icon grid: an 824 pt rounded square centred on a 1024 canvas,
// leaving room for the system drop shadow.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

// A soft shadow under the tile, so it sits on the Dock like system icons do.
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowBlurRadius = 28
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.black.setFill()
squircle.fill()
NSGraphicsContext.restoreGraphicsState()

// Everything below is clipped to the tile.
NSGraphicsContext.saveGraphicsState()
squircle.addClip()

// The sky: indigo at the top to plum at the bottom. Angle -90° runs top to bottom.
NSGradient(colors: [rgb(14, 10, 36), rgb(52, 14, 58)])!.draw(in: tile, angle: -90)

// The ember glow sitting on the bottom edge.
let glow = NSGradient(colors: [rgb(255, 110, 45, 0.75), rgb(255, 110, 45, 0)])!
glow.draw(
    fromCenter: NSPoint(x: 512, y: 100), radius: 0,
    toCenter: NSPoint(x: 512, y: 100), radius: 520,
    options: []
)

// A gauge arc across the upper half, cyan to amber. AppKit angles run
// counter-clockwise from 3 o'clock, so 200° → -20° sweeps over the top.
let arcCenter = NSPoint(x: 512, y: 470)
let arcPath = NSBezierPath()
arcPath.appendArc(withCenter: arcCenter, radius: 300, startAngle: 200, endAngle: -20, clockwise: true)
arcPath.lineWidth = 46
arcPath.lineCapStyle = .round
NSGraphicsContext.saveGraphicsState()
// Stroke the arc, turn the stroke into a clip, then paint a gradient through it.
let arcOutline = arcPath.cgPath.copy(strokingWithWidth: 46, lineCap: .round, lineJoin: .round, miterLimit: 10)
let context = NSGraphicsContext.current!.cgContext
context.addPath(arcOutline)
context.clip()
NSGradient(colors: [rgb(56, 230, 255), rgb(51, 115, 255), rgb(255, 64, 128), rgb(255, 179, 64)])!
    .draw(in: NSRect(x: 180, y: 300, width: 664, height: 500), angle: 0)
NSGraphicsContext.restoreGraphicsState()

// Speed streaks trailing to the left of the bird.
let streaks: [(y: Double, x: Double, length: Double, width: Double)] = [
    (520, 190, 230, 18), (465, 150, 260, 22), (410, 210, 190, 16),
]
for streak in streaks {
    let rect = NSRect(x: streak.x, y: streak.y - streak.width / 2, width: streak.length, height: streak.width)
    let bar = NSBezierPath(roundedRect: rect, xRadius: streak.width / 2, yRadius: streak.width / 2)
    NSGraphicsContext.saveGraphicsState()
    bar.addClip()
    NSGradient(colors: [rgb(255, 160, 70, 0), rgb(255, 190, 110, 0.95)])!.draw(in: rect, angle: 0)
    NSGraphicsContext.restoreGraphicsState()
}

// The bird, in warm white.
let symbolConfig = NSImage.SymbolConfiguration(pointSize: 330, weight: .bold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [rgb(255, 244, 230)]))
let bird = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: nil)!
    .withSymbolConfiguration(symbolConfig)!
let size = bird.size
bird.draw(in: NSRect(x: 560 - size.width / 2, y: 470 - size.height / 2, width: size.width, height: size.height))

NSGraphicsContext.restoreGraphicsState() // end tile clip
NSGraphicsContext.restoreGraphicsState()

// `try` without `do`/`catch` at top level: an error ends the script with a
// message, which is what we want for a build tool.
try bitmap.representation(using: .png, properties: [:])!.write(to: outputURL)
print("Wrote \(outputURL.path)")
