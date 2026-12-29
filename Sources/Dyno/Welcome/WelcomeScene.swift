import DynoCore
import SwiftUI

/// The picture behind the welcome: the sun comes up and Dyno looks over the hills. Drawn by Dyno itself, from shapes only.
struct WelcomeScene: View {
    static let size = CGSize(width: 940, height: 600)
    /// Nothing moves with Reduce Motion, and the picture shows its last moment.
    let moves: Bool
    @State private var start = Date()
    /// Nothing is drawn for a window that is covered or on another Space.
    @State private var inSight = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moves || !inSight)) { timeline in
            let time = moves ? max(0, timeline.date.timeIntervalSince(start)) : 60
            Canvas { context, size in
                context.scaleBy(x: size.width / Self.size.width, y: size.height / Self.size.height)
                Self.draw(context, at: time, moves: moves)
            }
        }
        .onAppear { start = Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            if let window = note.object as? WelcomeWindow.Window { inSight = window.occlusionState.contains(.visible) }
        }
        .accessibilityHidden(true)
    }

    private static let night = Color(hex: 0x1C1033), plum = Color(hex: 0x4A1547), berry = Color(hex: 0x9C2650), coral = Color(hex: 0xF0604D), apricot = Color(hex: 0xFFB070), cream = Color(hex: 0xFFE9C4)

    /// 0 to 1 between two moments, fast first and slow at the end.
    private static func eased(_ time: Double, from start: Double, for duration: Double) -> Double {
        let part = min(1, max(0, (time - start) / duration))
        return 1 - pow(1 - part, 4)
    }

    private static func draw(_ context: GraphicsContext, at time: Double, moves: Bool) {
        let area = CGRect(origin: .zero, size: size)
        let dawn = eased(time, from: 0, for: 3.2), drift = moves ? time : 0

        context.fill(Path(area), with: .linearGradient(Gradient(stops: [.init(color: night, location: 0), .init(color: plum, location: 0.3), .init(color: berry, location: 0.55), .init(color: coral, location: 0.78), .init(color: apricot, location: 1)]), startPoint: CGPoint(x: 0, y: -160 + 60 * (1 - dawn)), endPoint: CGPoint(x: 120, y: 470 + 330 * (1 - dawn))))
        stars(context, at: drift, strength: 1 - 0.35 * dawn)

        let sun = CGPoint(x: 668, y: 560 - 310 * dawn)
        for (radius, strength) in [(430.0, 0.16), (320, 0.2), (240, 0.3)] {
            context.fill(circle(sun, radius), with: .radialGradient(Gradient(colors: [cream.opacity(strength), cream.opacity(0)]), center: sun, startRadius: 150, endRadius: radius))
        }
        context.fill(circle(sun, 186), with: .linearGradient(Gradient(colors: [cream, apricot]), startPoint: CGPoint(x: sun.x, y: sun.y - 186), endPoint: CGPoint(x: sun.x, y: sun.y + 186)))
        clouds(context, at: drift)
        birds(context, at: drift, arrival: eased(time, from: 1.2, for: 3))

        // Behind the words.
        context.fill(Path(area), with: .linearGradient(Gradient(colors: [Color(hex: 0x2A0E3A).opacity(0.94), Color(hex: 0x4A1547).opacity(0.74), berry.opacity(0)]), startPoint: CGPoint(x: 0, y: 300), endPoint: CGPoint(x: 500, y: 250)))

        volcano(context, at: drift, rise: dawn)
        context.fill(hills(base: 452 + 60 * (1 - dawn), heights: (26, 13), lengths: (0.0095, 0.021), offset: 0.6), with: .linearGradient(Gradient(colors: [berry, plum]), startPoint: CGPoint(x: 0, y: 420), endPoint: CGPoint(x: 0, y: 600)))

        let up = eased(time, from: 0.55, for: 2), breath = moves ? sin(time * 1.3) * 3 : 0
        context.withCGContext { graphics in
            DinosaurPortrait.draw(in: graphics, rect: CGRect(x: 376, y: 88 + 520 * (1 - up) + breath, width: 540, height: 540), eyeOpenness: moves ? DinosaurMark.eyeOpenness(at: time) : 1, tilt: moves ? DinosaurMark.tilt(at: time) - 6 * (1 - up) : 0)
        }

        let near = 80 * (1 - eased(time, from: 0.1, for: 2.4))
        context.fill(hills(base: 498 + near, heights: (22, 10), lengths: (0.0082, 0.019), offset: 3.1), with: .linearGradient(Gradient(colors: [Color(hex: 0x5A1A4A), Color(hex: 0x2B1138)]), startPoint: CGPoint(x: 0, y: 470), endPoint: CGPoint(x: 0, y: 600)))
        for (x, height, lean) in [(838.0, 118.0, -0.10), (884, 156, 0.08), (440, 72, 0.10)] {
            tree(context, foot: CGPoint(x: x, y: 545 + near * 1.3), height: height, lean: lean, sway: moves ? sin(time * 0.9 + x) * 0.025 : 0)
        }
        context.fill(hills(base: 552 + near * 1.5, heights: (14, 7), lengths: (0.0075, 0.024), offset: 5.2), with: .color(Color(hex: 0x160B22)))
        for (x, scale) in [(470.0, 1.0), (560, 0.7), (762, 1.1), (330, 0.8), (930, 1)] { fern(context, foot: CGPoint(x: x, y: 566 + near * 1.5), scale: scale, sway: moves ? sin(time * 1.1 + x) * 0.05 : 0) }
    }

    private static func circle(_ center: CGPoint, _ radius: Double) -> Path { Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)) }

    private static func stars(_ context: GraphicsContext, at time: Double, strength: Double) {
        for index in 0..<90 {
            // The same places every time.
            let x = (Double(index) * 0.618034).truncatingRemainder(dividingBy: 1) * 940, y = pow((Double(index) * 0.754877).truncatingRemainder(dividingBy: 1), 1.5) * 300
            let twinkle = 0.65 + 0.35 * sin(time * (0.8 + Double(index % 5) * 0.3) + Double(index))
            context.fill(circle(CGPoint(x: x, y: y), index % 9 == 0 ? 1.7 : 0.9), with: .color(cream.opacity(strength * twinkle * (1 - y / 320) * 0.9)))
        }
    }
    private static func clouds(_ context: GraphicsContext, at time: Double) {
        for (x, y, width, height, speed) in [(500.0, 300.0, 210.0, 13.0, 3.0), (585, 320, 150, 9, 3), (800, 212, 190, 11, 4.5), (850, 230, 110, 8, 4.5), (300, 372, 240, 12, 2), (720, 352, 260, 10, 2.4)] {
            let place = (x + time * speed + 300).truncatingRemainder(dividingBy: 1500) - 300
            context.fill(Path(roundedRect: CGRect(x: place, y: y, width: width, height: height), cornerRadius: height / 2), with: .color(cream.opacity(0.26)))
        }
    }
    private static func birds(_ context: GraphicsContext, at time: Double, arrival: Double) {
        for (x, y, scale, phase) in [(478.0, 128.0, 1.0, 0.0), (520, 104, 0.7, 1.4), (446, 96, 0.55, 2.6)] {
            let flap = sin(time * 3.2 + phase) * 5, left = x - 90 * (1 - arrival) + sin(time * 0.3 + phase) * 6
            var wings = Path()
            wings.move(to: CGPoint(x: -26, y: -4 - flap)); wings.addQuadCurve(to: .zero, control: CGPoint(x: -12, y: -14)); wings.addQuadCurve(to: CGPoint(x: 26, y: -4 - flap), control: CGPoint(x: 12, y: -14))
            wings.addQuadCurve(to: CGPoint(x: 0, y: 7), control: CGPoint(x: 11, y: -4)); wings.addQuadCurve(to: CGPoint(x: -26, y: -4 - flap), control: CGPoint(x: -11, y: -4))
            context.fill(wings.applying(CGAffineTransform(translationX: left, y: y).scaledBy(x: scale, y: scale)), with: .color(night.opacity(0.75 * arrival)))
        }
    }
    private static func volcano(_ context: GraphicsContext, at time: Double, rise: Double) {
        let foot = 480 + 50 * (1 - rise)
        for index in 0..<6 {
            let age = (time * 0.09 + Double(index) / 6).truncatingRemainder(dividingBy: 1)
            context.fill(circle(CGPoint(x: 402 + age * 46 + sin(age * 7 + Double(index)) * 5, y: foot - 158 - age * 120), 8 + age * 24), with: .color(cream.opacity(0.2 * (1 - age))))
        }
        var cone = Path()
        cone.move(to: CGPoint(x: 236, y: foot)); cone.addQuadCurve(to: CGPoint(x: 382, y: foot - 156), control: CGPoint(x: 340, y: foot - 44))
        cone.addQuadCurve(to: CGPoint(x: 422, y: foot - 156), control: CGPoint(x: 402, y: foot - 144)); cone.addQuadCurve(to: CGPoint(x: 580, y: foot), control: CGPoint(x: 468, y: foot - 44)); cone.closeSubpath()
        context.fill(cone, with: .linearGradient(Gradient(colors: [Color(hex: 0xB8354F), berry]), startPoint: CGPoint(x: 0, y: foot - 156), endPoint: CGPoint(x: 0, y: foot)))
    }
    private static func hills(base: Double, heights: (Double, Double), lengths: (Double, Double), offset: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 620))
        for x in stride(from: 0.0, through: 940, by: 10) { path.addLine(to: CGPoint(x: x, y: base + heights.0 * sin(x * lengths.0 + offset) + heights.1 * sin(x * lengths.1 + offset * 2))) }
        path.addLine(to: CGPoint(x: 940, y: 620)); path.closeSubpath()
        return path
    }
    /// A tree fern: a leaning trunk and a crown of long leaves.
    private static func tree(_ context: GraphicsContext, foot: CGPoint, height: Double, lean: Double, sway: Double) {
        let top = CGPoint(x: foot.x + height * (lean + sway), y: foot.y - height), shade = GraphicsContext.Shading.color(Color(hex: 0x230F30))
        var trunk = Path()
        trunk.move(to: foot); trunk.addQuadCurve(to: top, control: CGPoint(x: foot.x, y: foot.y - height * 0.55))
        context.stroke(trunk, with: shade, style: StrokeStyle(lineWidth: height * 0.055, lineCap: .round))
        for index in 0..<9 {
            let angle = Double.pi * (1.08 + 0.105 * Double(index)) + sway, length = height * 0.46
            let tip = CGPoint(x: top.x + cos(angle) * length, y: top.y + sin(angle) * length * 0.62 + length * 0.34)
            let middle = CGPoint(x: top.x + cos(angle) * length * 0.62, y: top.y + sin(angle) * length * 0.95)
            var leaf = Path()
            leaf.move(to: top); leaf.addQuadCurve(to: tip, control: CGPoint(x: middle.x, y: middle.y - 7)); leaf.addQuadCurve(to: top, control: CGPoint(x: middle.x, y: middle.y + 7))
            context.fill(leaf, with: shade)
        }
    }
    private static func fern(_ context: GraphicsContext, foot: CGPoint, scale: Double, sway: Double) {
        for index in 0..<7 {
            let angle = -Double.pi / 2 + (Double(index) - 3) * 0.36 + sway, length = (46 - abs(Double(index) - 3) * 5) * scale
            let tip = CGPoint(x: foot.x + cos(angle) * length, y: foot.y + sin(angle) * length), side = 6 * scale
            var leaf = Path()
            leaf.move(to: foot)
            leaf.addQuadCurve(to: tip, control: CGPoint(x: foot.x + cos(angle) * length * 0.5 - side, y: foot.y + sin(angle) * length * 0.6))
            leaf.addQuadCurve(to: foot, control: CGPoint(x: foot.x + cos(angle) * length * 0.5 + side, y: foot.y + sin(angle) * length * 0.6))
            context.fill(leaf, with: .color(Color(hex: 0x160B22)))
        }
    }
}

extension Color {
    fileprivate init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1) }
}
