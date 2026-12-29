import CoreGraphics
import Foundation

public enum DinosaurPortrait {
    public static let brandColor = AccentColor(hex: 0xE9454F)

    private static func mixed(_ color: AccentColor, with other: AccentColor, amount: Double) -> AccentColor {
        AccentColor(red: color.red + (other.red - color.red) * amount, green: color.green + (other.green - color.green) * amount, blue: color.blue + (other.blue - color.blue) * amount)
    }

    private static func color(_ value: AccentColor) -> CGColor { CGColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: 1) }

    private static func path(_ points: (CGMutablePath) -> Void) -> CGPath {
        let result = CGMutablePath()
        points(result)
        return result
    }

    public static func outline() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 267, y: 801))
            shape.addCurve(to: CGPoint(x: 246, y: 606), control1: CGPoint(x: 282, y: 727), control2: CGPoint(x: 267, y: 670))
            shape.addCurve(to: CGPoint(x: 184, y: 421), control1: CGPoint(x: 181, y: 573), control2: CGPoint(x: 157, y: 493))
            shape.addCurve(to: CGPoint(x: 405, y: 209), control1: CGPoint(x: 173, y: 304), control2: CGPoint(x: 277, y: 198))
            shape.addCurve(to: CGPoint(x: 581, y: 282), control1: CGPoint(x: 491, y: 193), control2: CGPoint(x: 554, y: 225))
            shape.addCurve(to: CGPoint(x: 818, y: 293), control1: CGPoint(x: 665, y: 269), control2: CGPoint(x: 752, y: 259))
            shape.addCurve(to: CGPoint(x: 910, y: 415), control1: CGPoint(x: 883, y: 302), control2: CGPoint(x: 924, y: 359))
            shape.addCurve(to: CGPoint(x: 864, y: 489), control1: CGPoint(x: 916, y: 460), control2: CGPoint(x: 897, y: 488))
            shape.addCurve(to: CGPoint(x: 759, y: 618), control1: CGPoint(x: 851, y: 552), control2: CGPoint(x: 817, y: 592))
            shape.addCurve(to: CGPoint(x: 502, y: 657), control1: CGPoint(x: 674, y: 656), control2: CGPoint(x: 579, y: 668))
            shape.addCurve(to: CGPoint(x: 470, y: 794), control1: CGPoint(x: 489, y: 708), control2: CGPoint(x: 497, y: 759))
            shape.addQuadCurve(to: CGPoint(x: 440, y: 815), control: CGPoint(x: 465, y: 815))
            shape.addLine(to: CGPoint(x: 291, y: 815))
            shape.addQuadCurve(to: CGPoint(x: 267, y: 801), control: CGPoint(x: 273, y: 815))
            shape.closeSubpath()
        }
    }

    private static func neck() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 254, y: 574)); shape.addCurve(to: CGPoint(x: 466, y: 620), control1: CGPoint(x: 317, y: 658), control2: CGPoint(x: 401, y: 656))
            shape.addCurve(to: CGPoint(x: 469, y: 815), control1: CGPoint(x: 445, y: 712), control2: CGPoint(x: 499, y: 763))
            shape.addLine(to: CGPoint(x: 267, y: 815)); shape.closeSubpath()
        }
    }

    private static func jaw() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 385, y: 564)); shape.addCurve(to: CGPoint(x: 864, y: 489), control1: CGPoint(x: 509, y: 566), control2: CGPoint(x: 739, y: 563))
            shape.addCurve(to: CGPoint(x: 759, y: 618), control1: CGPoint(x: 851, y: 552), control2: CGPoint(x: 817, y: 592))
            shape.addCurve(to: CGPoint(x: 502, y: 657), control1: CGPoint(x: 674, y: 656), control2: CGPoint(x: 579, y: 668))
            shape.addCurve(to: CGPoint(x: 385, y: 564), control1: CGPoint(x: 424, y: 650), control2: CGPoint(x: 383, y: 610)); shape.closeSubpath()
        }
    }

    private static func muzzle() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 543, y: 362)); shape.addCurve(to: CGPoint(x: 818, y: 293), control1: CGPoint(x: 629, y: 288), control2: CGPoint(x: 741, y: 268))
            shape.addCurve(to: CGPoint(x: 910, y: 415), control1: CGPoint(x: 883, y: 302), control2: CGPoint(x: 924, y: 359))
            shape.addCurve(to: CGPoint(x: 864, y: 489), control1: CGPoint(x: 916, y: 460), control2: CGPoint(x: 897, y: 488))
            shape.addCurve(to: CGPoint(x: 543, y: 362), control1: CGPoint(x: 663, y: 535), control2: CGPoint(x: 513, y: 466)); shape.closeSubpath()
        }
    }

    private static func mouth() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 446, y: 475)); shape.addCurve(to: CGPoint(x: 872, y: 467), control1: CGPoint(x: 572, y: 548), control2: CGPoint(x: 744, y: 545))
            shape.addCurve(to: CGPoint(x: 614, y: 599), control1: CGPoint(x: 819, y: 561), control2: CGPoint(x: 717, y: 611))
            shape.addCurve(to: CGPoint(x: 446, y: 475), control1: CGPoint(x: 534, y: 593), control2: CGPoint(x: 476, y: 550)); shape.closeSubpath()
        }
    }

    private static func teeth() -> CGPath {
        path { shape in
            for (horizontal, vertical) in [(548.0, 514.0), (650.0, 527.0), (751.0, 514.0)] {
                shape.move(to: CGPoint(x: horizontal, y: vertical)); shape.addLine(to: CGPoint(x: horizontal + 17, y: vertical + 31))
                shape.addQuadCurve(to: CGPoint(x: horizontal + 29, y: vertical + 30), control: CGPoint(x: horizontal + 24, y: vertical + 41))
                shape.addLine(to: CGPoint(x: horizontal + 46, y: vertical - 1)); shape.closeSubpath()
            }
        }
    }

    private static func brow() -> CGPath {
        path { shape in
            shape.move(to: CGPoint(x: 478, y: 285)); shape.addCurve(to: CGPoint(x: 563, y: 283), control1: CGPoint(x: 508, y: 268), control2: CGPoint(x: 539, y: 268))
        }
    }

    public static func draw(in context: CGContext, rect: CGRect, eyeOpenness: CGFloat = 1, tilt: Double = 0) {
        context.saveGState()
        defer { context.restoreGState() }
        let side = min(rect.width, rect.height)
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: CGFloat(tilt * .pi / 180))
        context.scaleBy(x: side / 1000, y: side / 1000)
        context.translateBy(x: -500, y: -500)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let dark = AccentColor(hex: 0x62352C)
        let cream = AccentColor(hex: 0xF8D0A1)
        func fill(_ shape: CGPath, _ shade: AccentColor) { context.addPath(shape); context.setFillColor(color(shade)); context.fillPath() }
        context.saveGState(); context.addPath(outline()); context.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [color(mixed(brandColor, with: .white, amount: 0.19)), color(mixed(brandColor, with: dark, amount: 0.21))] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 300, y: 220), end: CGPoint(x: 730, y: 800), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        fill(neck(), mixed(brandColor, with: dark, amount: 0.36))
        fill(CGPath(ellipseIn: CGRect(x: 257, y: 390, width: 320, height: 224), transform: nil), mixed(brandColor, with: cream, amount: 0.24))
        fill(jaw(), cream)
        fill(muzzle(), mixed(brandColor, with: cream, amount: 0.25))
        fill(mouth(), dark)
        fill(teeth(), AccentColor(hex: 0xFFF5DF))
        context.saveGState()
        let openness = min(1, max(0.08, eyeOpenness))
        let eye = CGRect(x: 489, y: 335 - 49 * openness, width: 80, height: 98 * openness)
        context.addEllipse(in: eye); context.clip()
        context.setFillColor(color(AccentColor(hex: 0xFFF8E7))); context.fill(CGRect(x: 480, y: 275, width: 100, height: 120))
        fill(CGPath(ellipseIn: CGRect(x: 529, y: 311, width: 33, height: 54), transform: nil), dark)
        fill(CGPath(ellipseIn: CGRect(x: 531, y: 317, width: 10, height: 12), transform: nil), .white)
        context.restoreGState()
        fill(CGPath(ellipseIn: CGRect(x: 836, y: 366, width: 19, height: 13), transform: nil), dark)
        context.addPath(brow()); context.setStrokeColor(color(dark)); context.setLineWidth(13); context.setLineCap(.round); context.strokePath()
        context.restoreGState()
        context.addPath(outline()); context.setStrokeColor(color(dark)); context.setLineWidth(7); context.setLineJoin(.round); context.strokePath()
    }

    public static func svg(animated: Bool) -> String {
        func data(_ path: CGPath) -> String {
            var commands: [String] = []
            path.applyWithBlock { pointer in
                let element = pointer.pointee
                func point(_ index: Int) -> String { "\(Int(element.points[index].x)) \(Int(element.points[index].y))" }
                switch element.type {
                case .moveToPoint: commands.append("M \(point(0))")
                case .addLineToPoint: commands.append("L \(point(0))")
                case .addQuadCurveToPoint: commands.append("Q \(point(0)) \(point(1))")
                case .addCurveToPoint: commands.append("C \(point(0)) \(point(1)) \(point(2))")
                case .closeSubpath: commands.append("Z")
                @unknown default: break
                }
            }
            return commands.joined(separator: " ")
        }
        let blink = animated ? "<animate attributeName=\"ry\" values=\"49;49;3.92;49;49\" keyTimes=\"0;0.636;0.664;0.691;1\" dur=\"4.4s\" repeatCount=\"indefinite\"/>" : ""
        let tilt = animated ? "<animateTransform attributeName=\"transform\" type=\"rotate\" values=\"0 500 500;1.8 500 500;0 500 500;-1.8 500 500;0 500 500\" dur=\"4.4s\" repeatCount=\"indefinite\"/>" : ""
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 1000" role="img" aria-label="Dyno expressive dinosaur logo">
        <title>Dyno smiling red dinosaur</title>
        <defs><linearGradient id="body" x1="0" y1="0" x2="1" y2="1"><stop stop-color="\(mixed(brandColor, with: .white, amount: 0.19).hexString)"/><stop offset="1" stop-color="\(mixed(brandColor, with: AccentColor(hex: 0x62352C), amount: 0.21).hexString)"/></linearGradient><clipPath id="bodyClip"><path d="\(data(outline()))"/></clipPath><clipPath id="eye"><ellipse cx="529" cy="335" rx="40" ry="49">\(blink)</ellipse></clipPath></defs>
        <g>\(tilt)<g clip-path="url(#bodyClip)"><path d="\(data(outline()))" fill="url(#body)"/>
        <path d="\(data(neck()))" fill="\(mixed(brandColor, with: AccentColor(hex: 0x62352C), amount: 0.36).hexString)"/><ellipse cx="417" cy="502" rx="160" ry="112" fill="\(mixed(brandColor, with: AccentColor(hex: 0xF8D0A1), amount: 0.24).hexString)"/>
        <path d="\(data(jaw()))" fill="#F8D0A1"/><path d="\(data(muzzle()))" fill="\(mixed(brandColor, with: AccentColor(hex: 0xF8D0A1), amount: 0.25).hexString)"/>
        <path d="\(data(mouth()))" fill="#62352C"/><path d="\(data(teeth()))" fill="#FFF5DF"/>
        <g clip-path="url(#eye)"><ellipse cx="529" cy="335" rx="40" ry="49" fill="#FFF8E7"/><ellipse cx="545.5" cy="338" rx="16.5" ry="27" fill="#62352C"/><ellipse cx="536" cy="323" rx="5" ry="6" fill="white"/></g>
        <ellipse cx="845.5" cy="372.5" rx="9.5" ry="6.5" fill="#62352C"/>
        <path d="\(data(brow()))" fill="none" stroke="#62352C" stroke-width="13" stroke-linecap="round"/></g><path d="\(data(outline()))" fill="none" stroke="#62352C" stroke-width="7" stroke-linejoin="round"/></g></svg>
        """
    }
}
