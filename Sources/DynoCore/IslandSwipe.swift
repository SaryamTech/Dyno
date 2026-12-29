import Foundation

public struct IslandSwipeTracker {
    private enum Axis { case undecided, vertical, horizontal }
    private var horizontal: Double = 0
    private var vertical: Double = 0
    private var axis = Axis.undecided
    private var triggered = false
    private var lastEvent: TimeInterval = -.infinity

    public init() {}
    /// True only once the current gesture has committed to a horizontal tab swipe.
    public var isHorizontal: Bool { axis == .horizontal || triggered }

    public mutating func consume(horizontal deltaX: Double, vertical deltaY: Double, timestamp: TimeInterval, began: Bool = false, ended: Bool = false, momentum: Bool = false, phased: Bool = true) -> Int? {
        guard !momentum, deltaX.isFinite, deltaY.isFinite, timestamp.isFinite else { return nil }
        if began || (!phased && timestamp - lastEvent > 0.25) {
            horizontal = 0
            vertical = 0
            axis = .undecided
            triggered = false
        }
        lastEvent = timestamp
        defer {
            if ended {
                horizontal = 0
                vertical = 0
                axis = .undecided
                triggered = false
            }
        }
        guard !triggered, axis != .vertical else { return nil }
        horizontal += deltaX
        vertical += deltaY
        let absX = abs(horizontal), absY = abs(vertical)
        if axis == .undecided {
            if absY >= 6, absY >= absX {
                axis = .vertical
                return nil
            }
            if absX >= 12, absX > absY * 2 {
                axis = .horizontal
            }
        }
        guard absX >= 50, absX > absY * 1.5 else { return nil }
        axis = .horizontal
        triggered = true
        return horizontal > 0 ? -1 : 1
    }
}
