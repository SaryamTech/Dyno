import CoreGraphics
import Foundation

public enum DinosaurMark {
    public static func outline() -> CGPath { DinosaurPortrait.outline() }

    public static func path(in rect: CGRect, eyeOpenness: CGFloat = 1) -> CGPath {
        let path = CGMutablePath()
        path.addPath(outline())
        let eyeHeight = 19 * min(1, max(0.08, eyeOpenness))
        path.addEllipse(in: CGRect(x: 509, y: 335 - eyeHeight, width: 38, height: eyeHeight * 2))
        path.addEllipse(in: CGRect(x: 836, y: 366, width: 19, height: 13))
        let side = min(rect.width, rect.height)
        var transform = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2).scaledBy(x: side / 1000, y: side / 1000)
        return path.copy(using: &transform)!
    }

    public static func eyeOpenness(at time: TimeInterval) -> CGFloat {
        let phase = time.truncatingRemainder(dividingBy: 4.4)
        guard phase >= 2.8, phase <= 3.04 else { return 1 }
        return CGFloat(max(0.08, abs(phase - 2.92) / 0.12))
    }

    public static func tilt(at time: TimeInterval) -> Double { sin(time * .pi * 2 / 4.4) * 1.8 }
}
