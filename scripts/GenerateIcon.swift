import AppKit
import DynoCore
import ImageIO
import UniformTypeIdentifiers

let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let branding = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: branding, withIntermediateDirectories: true)

func render(pixels: Int, tile: Bool, time: TimeInterval = 0) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1000, y: CGFloat(pixels) / 1000)
    context.translateBy(x: 0, y: 1000)
    context.scaleBy(x: 1, y: -1)
    if tile {
        context.addPath(CGPath(roundedRect: CGRect(x: 42, y: 42, width: 916, height: 916), cornerWidth: 211, cornerHeight: 211, transform: nil))
        context.saveGState()
        context.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [NSColor(srgbRed: 0.14, green: 0.12, blue: 0.14, alpha: 1).cgColor, NSColor(srgbRed: 0.035, green: 0.03, blue: 0.04, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 1000, y: 1000), options: [])
        context.restoreGState()
    }
    DinosaurPortrait.draw(in: context, rect: CGRect(x: 0, y: 0, width: 1000, height: 1000), eyeOpenness: DinosaurMark.eyeOpenness(at: time), tilt: DinosaurMark.tilt(at: time))
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        try writePNG(render(pixels: size * scale, tile: true), to: iconset.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
try writePNG(render(pixels: 1024, tile: true), to: branding.appendingPathComponent("Dyno-Icon.png"))
try writePNG(render(pixels: 1024, tile: false), to: branding.appendingPathComponent("Dyno-Mark.png"))

let animation = CGImageDestinationCreateWithURL(branding.appendingPathComponent("Dyno-Mark-Animated.gif") as CFURL, UTType.gif.identifier as CFString, 53, nil)!
CGImageDestinationSetProperties(animation, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for frame in 0..<53 {
    CGImageDestinationAddImage(animation, render(pixels: 320, tile: false, time: Double(frame) / 12), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / 12]] as CFDictionary)
}
guard CGImageDestinationFinalize(animation) else { throw CocoaError(.fileWriteUnknown) }

for animated in [false, true] {
    try DinosaurPortrait.svg(animated: animated).write(to: branding.appendingPathComponent(animated ? "Dyno-Mark-Animated.svg" : "Dyno-Mark.svg"), atomically: true, encoding: .utf8)
}
