// Renders an SVG to a square PNG with macOS's own SVG support, so no extra tools are needed.
// Usage: swift scripts/brand/render_png.swift <input.svg> <output.png> <pixels> [opaque]
// Pass "opaque" for the app icon: iPadOS requires an icon with no transparency.
import AppKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 4, let pixels = Int(args[3]),
      let image = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write("usage: render_png.swift <input.svg> <output.png> <pixels> [opaque]\n".data(using: .utf8)!)
    exit(1)
}
let opaque = args.count > 4 && args[4] == "opaque"

let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
guard let context = CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue) else { exit(1) }
context.interpolationQuality = .high

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
NSGraphicsContext.restoreGraphicsState()

guard let cgImage = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: args[2]) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(destination, cgImage, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
