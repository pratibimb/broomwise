// Draws the app icon from original shapes (Apple's SF Symbols may not be used in app icons).
import AppKit
let img = NSImage(size: NSSize(width: 1024, height: 1024))
img.lockFocus()
let tile = NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 210, yRadius: 210)
NSGradient(colors: [NSColor(red: 0.05, green: 0.45, blue: 0.47, alpha: 1), NSColor(red: 0.30, green: 0.76, blue: 0.58, alpha: 1)])!.draw(in: tile, angle: -45)
let tilt = NSAffineTransform()
tilt.translateX(by: 512, yBy: 512); tilt.rotate(byDegrees: -35); tilt.concat()
NSColor.white.setFill()
NSBezierPath(roundedRect: NSRect(x: -28, y: -20, width: 56, height: 400), xRadius: 28, yRadius: 28).fill()
NSBezierPath(roundedRect: NSRect(x: -110, y: -90, width: 220, height: 80), xRadius: 24, yRadius: 24).fill()
for i in 0..<5 {
    let x = CGFloat(i - 2)
    let b = NSBezierPath()
    b.lineWidth = 36; b.lineCapStyle = .round
    b.move(to: NSPoint(x: x * 44, y: -110))
    b.line(to: NSPoint(x: x * 78, y: -330 + abs(x) * 14))
    NSColor.white.setStroke(); b.stroke()
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
