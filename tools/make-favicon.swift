// Render a rounded-corner PNG favicon from the source app icon.
// Build: swiftc -O tools/make-favicon.swift -o /tmp/make-favicon
// Usage: make-favicon <source.png> <output.png> <size> [radius-ratio]
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 4 || args.count == 5,
      let size = Int(args[3]), size >= 16, size <= 1024,
      let source = NSImage(contentsOfFile: args[1]) else {
    fputs("usage: make-favicon source.png output.png size [radius-ratio]\n", stderr)
    exit(2)
}
let ratio = args.count == 5 ? (Double(args[4]) ?? 0.22) : 0.22
let radius = CGFloat(Double(size) * ratio)
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else { exit(3) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let rect = NSRect(x: 0, y: 0, width: size, height: size)
let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
path.addClip()
source.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(4) }
try png.write(to: URL(fileURLWithPath: args[2]))
