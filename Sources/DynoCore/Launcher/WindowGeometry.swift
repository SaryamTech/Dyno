import CoreGraphics
import Foundation

/// Where a window can be put. All frames use a top-left origin, like the Accessibility interface.
public enum WindowTile: String, CaseIterable, Codable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, almostMaximize, center, larger, smaller

    public var title: String {
        switch self {
        case .leftHalf: return "Left half"; case .rightHalf: return "Right half"; case .topHalf: return "Top half"; case .bottomHalf: return "Bottom half"
        case .topLeft: return "Top left quarter"; case .topRight: return "Top right quarter"; case .bottomLeft: return "Bottom left quarter"; case .bottomRight: return "Bottom right quarter"
        case .firstThird: return "First third"; case .centerThird: return "Middle third"; case .lastThird: return "Last third"
        case .firstTwoThirds: return "First two thirds"; case .lastTwoThirds: return "Last two thirds"
        case .maximize: return "Fill the screen"; case .almostMaximize: return "Nearly fill the screen"; case .center: return "Centre"
        case .larger: return "Make larger"; case .smaller: return "Make smaller"
        }
    }

    /// The part of the area this placement covers, in twelfths horizontally and halves vertically.
    private var cells: (x: Int, width: Int, y: Int, height: Int)? {
        switch self {
        case .leftHalf: return (0, 6, 0, 2); case .rightHalf: return (6, 6, 0, 2); case .topHalf: return (0, 12, 0, 1); case .bottomHalf: return (0, 12, 1, 1)
        case .topLeft: return (0, 6, 0, 1); case .topRight: return (6, 6, 0, 1); case .bottomLeft: return (0, 6, 1, 1); case .bottomRight: return (6, 6, 1, 1)
        case .firstThird: return (0, 4, 0, 2); case .centerThird: return (4, 4, 0, 2); case .lastThird: return (8, 4, 0, 2)
        case .firstTwoThirds: return (0, 8, 0, 2); case .lastTwoThirds: return (4, 8, 0, 2)
        case .maximize: return (0, 12, 0, 2)
        case .almostMaximize, .center, .larger, .smaller: return nil
        }
    }

    public func frame(of window: CGRect, in area: CGRect, gap: CGFloat = 0) -> CGRect {
        if let cells {
            // Edges are rounded, not sizes, so neighbours always meet.
            func edgeX(_ cell: Int) -> CGFloat { (area.minX + area.width * CGFloat(cell) / 12).rounded() }
            func edgeY(_ cell: Int) -> CGFloat { (area.minY + area.height * CGFloat(cell) / 2).rounded() }
            let left = edgeX(cells.x) + (cells.x == 0 ? gap : gap / 2), right = edgeX(cells.x + cells.width) - (cells.x + cells.width == 12 ? gap : gap / 2)
            let top = edgeY(cells.y) + (cells.y == 0 ? gap : gap / 2), bottom = edgeY(cells.y + cells.height) - (cells.y + cells.height == 2 ? gap : gap / 2)
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        var size = window.size
        switch self {
        case .almostMaximize: size = CGSize(width: area.width * 0.9, height: area.height * 0.9)
        case .larger: size = CGSize(width: size.width + area.width * 0.1, height: size.height + area.height * 0.1)
        case .smaller: size = CGSize(width: max(320, size.width - area.width * 0.1), height: max(240, size.height - area.height * 0.1))
        default: break
        }
        size = CGSize(width: min(area.width, size.width).rounded(), height: min(area.height, size.height).rounded())
        let middle = self == .larger || self == .smaller ? CGPoint(x: window.midX, y: window.midY) : CGPoint(x: area.midX, y: area.midY)
        return WindowGeometry.inside(CGRect(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded(), width: size.width, height: size.height), area)
    }

    /// Asking for the same half again steps through two thirds and one third of the width.
    public func following(repeated times: Int) -> WindowTile {
        let cycle: [WindowTile]
        switch self {
        case .leftHalf: cycle = [.leftHalf, .firstTwoThirds, .firstThird]
        case .rightHalf: cycle = [.rightHalf, .lastTwoThirds, .lastThird]
        default: return self
        }
        return cycle[times % cycle.count]
    }
}

public enum WindowGeometry {
    static func inside(_ frame: CGRect, _ area: CGRect) -> CGRect {
        let width = min(frame.width, area.width), height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width), y: min(max(frame.minY, area.minY), area.maxY - height), width: width, height: height)
    }
    /// Position and size as shares of the area, so a layout also fits another display.
    public static func share(of frame: CGRect, in area: CGRect) -> [Double] {
        guard area.width > 0, area.height > 0 else { return [0, 0, 1, 1] }
        return [(frame.minX - area.minX) / area.width, (frame.minY - area.minY) / area.height, frame.width / area.width, frame.height / area.height].map(Double.init)
    }
    public static func frame(for share: [Double], in area: CGRect) -> CGRect {
        guard share.count == 4, share.allSatisfy(\.isFinite) else { return area }
        let frame = CGRect(x: area.minX + area.width * share[0], y: area.minY + area.height * share[1], width: area.width * max(0.05, share[2]), height: area.height * max(0.05, share[3]))
        return inside(CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded()), area)
    }
    public static func move(_ frame: CGRect, from area: CGRect, to other: CGRect) -> CGRect { self.frame(for: share(of: frame, in: area), in: other) }
}
