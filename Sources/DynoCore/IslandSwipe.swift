import Foundation

public struct IslandSwipeTracker {
    private var horizontal: Double = 0
    private var vertical: Double = 0
    private var triggered = false
    private var lastEvent: TimeInterval = -.infinity

    public init() {}

    public mutating func consume(horizontal deltaX: Double, vertical deltaY: Double, timestamp: TimeInterval, began: Bool = false, ended: Bool = false, momentum: Bool = false, phased: Bool = true) -> Int? {
        guard !momentum, deltaX.isFinite, deltaY.isFinite, timestamp.isFinite else { return nil }
        if began || (!phased && timestamp - lastEvent > 0.25) {
            horizontal = 0
            vertical = 0
            triggered = false
        }
        lastEvent = timestamp
        defer {
            if ended {
                horizontal = 0
                vertical = 0
                triggered = false
            }
        }
        guard !triggered else { return nil }
        horizontal += deltaX
        vertical += deltaY
        guard abs(horizontal) >= 50, abs(horizontal) > abs(vertical) * 1.5 else { return nil }
        triggered = true
        return horizontal > 0 ? -1 : 1
    }
}
