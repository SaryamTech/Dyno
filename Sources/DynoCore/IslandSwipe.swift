import Foundation

public struct IslandSwipeTracker {
    private enum Axis { case undecided, vertical, horizontal }
    private var horizontal: Double = 0
    private var vertical: Double = 0
    private var axis = Axis.undecided
    private var triggered = false
    private var lastEvent: TimeInterval = -.infinity
    private var lastVerticalAt: TimeInterval = -.infinity

    public init() {}
    /// True only once the current gesture has committed to a horizontal tab swipe.
    public var isHorizontal: Bool { axis == .horizontal || triggered }

    public mutating func consume(horizontal deltaX: Double, vertical deltaY: Double, timestamp: TimeInterval, began: Bool = false, ended: Bool = false, momentum: Bool = false, phased: Bool = true) -> Int? {
        guard deltaX.isFinite, deltaY.isFinite, timestamp.isFinite else { return nil }
        if momentum {
            if abs(deltaY) > 0.5, abs(deltaY) >= abs(deltaX) { lastVerticalAt = timestamp }
            return nil
        }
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
        guard !triggered, axis != .vertical else {
            if abs(deltaY) > 0.5 { lastVerticalAt = timestamp }
            return nil
        }
        horizontal += deltaX
        vertical += deltaY
        let absX = abs(horizontal), absY = abs(vertical)
        let recentlyScrolledVertically = timestamp - lastVerticalAt < 0.45
        if axis == .undecided {
            if absY >= 4, absY >= absX * 0.75 {
                axis = .vertical
                lastVerticalAt = timestamp
                return nil
            }
            let minHorizontal: Double = recentlyScrolledVertically ? 36 : 20
            let minRatio: Double = recentlyScrolledVertically ? 3.0 : 2.5
            if absX >= minHorizontal, absX > absY * minRatio {
                axis = .horizontal
            }
        }
        let triggerRatio: Double = recentlyScrolledVertically ? 2.5 : 1.5
        guard absX >= 50, absX > absY * triggerRatio else { return nil }
        axis = .horizontal
        triggered = true
        return horizontal > 0 ? -1 : 1
    }
}
