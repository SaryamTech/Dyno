import AppKit

// Draws the picture behind the installer window: DrawInstaller <file.png> <scale>
let size = CGSize(width: 640, height: 400), scale = Double(CommandLine.arguments[2])!
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let context = NSGraphicsContext.current!.cgContext
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha) }

// Light behind the names of the icons, which Finder writes in black.
NSGradient(colors: [color(0xFFF3DD), color(0xFFDDB0), color(0xFFB98A)])!.draw(in: CGRect(origin: .zero, size: size), angle: -90)
color(0xFFFFFF, 0.38).setFill()
NSBezierPath(ovalIn: CGRect(x: 170, y: 60, width: 300, height: 300)).fill()

func hills(_ base: Double, _ height: Double, _ length: Double, _ offset: Double, _ fill: NSColor) {
    let path = NSBezierPath()
    path.move(to: .zero)
    for x in stride(from: 0.0, through: 640, by: 8) { path.line(to: CGPoint(x: x, y: base + height * sin(x * length + offset) + height * 0.4 * sin(x * length * 2.3 + offset))) }
    path.line(to: CGPoint(x: 640, y: 0)); path.close()
    fill.setFill(); path.fill()
}
hills(62, 11, 0.011, 0.4, color(0xD84A55))
hills(40, 10, 0.013, 2.6, color(0x8A2350))
hills(18, 8, 0.012, 4.4, color(0x2B1138))

let arrow = NSBezierPath()
arrow.move(to: CGPoint(x: 268, y: 214)); arrow.curve(to: CGPoint(x: 370, y: 214), controlPoint1: CGPoint(x: 298, y: 234), controlPoint2: CGPoint(x: 340, y: 234))
arrow.move(to: CGPoint(x: 350, y: 233)); arrow.line(to: CGPoint(x: 372, y: 213)); arrow.line(to: CGPoint(x: 345, y: 203))
arrow.lineWidth = 6; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
color(0x9C2650).setStroke(); arrow.stroke()

let font = NSFont.systemFont(ofSize: 21, weight: .bold), rounded = NSFont(descriptor: font.fontDescriptor.withDesign(.rounded)!, size: 21)!
let words = NSAttributedString(string: "Drag Dyno into Applications", attributes: [.font: rounded, .foregroundColor: color(0x4A1547)])
words.draw(at: CGPoint(x: (640 - words.size().width) / 2, y: 338))
context.flush()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
