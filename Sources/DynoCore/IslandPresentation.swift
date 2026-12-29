import Foundation
import CoreGraphics

public enum IslandAppearance: String, Codable, CaseIterable, Sendable {
    case system, light, dark
}

public enum IslandLayout: CaseIterable, Sendable {
    case glance, media, focus, timers, weather, clipboard, shelf, notes, settings, controls, onboarding

    public var expandedSize: CGSize {
        CGSize(width: 560, height: 500)
    }
}

public struct IslandMetrics: Equatable, Sendable {
    public var frame: CGRect
    public var notchWidth: CGFloat
    public var headerHeight: CGFloat

    public init(frame: CGRect, notchWidth: CGFloat, headerHeight: CGFloat) {
        self.frame = frame; self.notchWidth = notchWidth; self.headerHeight = headerHeight
    }
    public static func make(screen: CGRect, visibleHeight: CGFloat, physicalNotchWidth: CGFloat, safeTop: CGFloat, floating: Bool, compactWidth: CGFloat, expanded: Bool, hovering: Bool, hasClock: Bool, layout: IslandLayout = .glance) -> IslandMetrics {
        let attached = !floating && physicalNotchWidth > 0
        let notchWidth = attached ? physicalNotchWidth : 0
        let restingHeight = attached ? max(44, safeTop + 10) : 44
        let headerHeight = expanded ? (attached ? max(36, safeTop + 3) : 36) : restingHeight
        let compactMinimum = attached ? notchWidth + (hasClock ? 184 : 72) : 200
        let requestedWidth = expanded ? max(layout.expandedSize.width, notchWidth + 128) : max(compactWidth, compactMinimum) + (hovering ? 24 : 0)
        let width = min(requestedWidth, max(1, screen.width - 32))
        let height = expanded ? max(headerHeight, min(layout.expandedSize.height, visibleHeight - 30)) : restingHeight + (hovering ? 6 : 0)
        let offset: CGFloat = attached ? 0 : 8
        return IslandMetrics(
            frame: CGRect(x: screen.midX - width / 2, y: screen.maxY - height - offset, width: width, height: height),
            notchWidth: notchWidth,
            headerHeight: headerHeight
        )
    }

    /// The window for a change from one frame to another. It holds both, so that the shape can move inside it without a resize.
    /// Frames that do not hang from the same point, as on two displays, share no window.
    public static func window(holding old: CGRect, and new: CGRect) -> CGRect {
        abs(old.midX - new.midX) < 1 && abs(old.maxY - new.maxY) < 1 ? old.union(new) : new
    }
}

public struct IslandHeaderContentMetrics: Equatable, Sendable {
    public let height: CGFloat
    public let scale: CGFloat
    public let symbolSize: CGFloat
    public let horizontalInset: CGFloat
    public let playbackWidth: CGFloat
    public let playbackTrailingInset: CGFloat

    public static func make(size: CGSize, restingHeight: CGFloat, notchWidth: CGFloat, expanded: Bool) -> IslandHeaderContentMetrics {
        let scale = expanded ? 1 : min(1.2, max(1, size.height / max(1, restingHeight)))
        let symbolSize = 18 * scale
        let wingWidth = max(0, (size.width - notchWidth) / 2)
        let horizontalInset: CGFloat
        if expanded { horizontalInset = notchWidth > 0 ? 30 : 20 }
        else if notchWidth > 0 { horizontalInset = max(0, min(20 * scale, wingWidth - symbolSize - 6)) }
        else { horizontalInset = 20 * scale }
        let centerFromEdge = horizontalInset + symbolSize / 2
        let playbackWidth = min(44 * scale, max(0, 2 * min(centerFromEdge, wingWidth - centerFromEdge)))
        return IslandHeaderContentMetrics(height: size.height, scale: scale, symbolSize: symbolSize, horizontalInset: horizontalInset, playbackWidth: playbackWidth, playbackTrailingInset: max(0, centerFromEdge - playbackWidth / 2))
    }
}

public enum IslandShortcutPolicy {
    public static func shouldExpand(forceShow: Bool, expanded: Bool, visible: Bool, onActiveSpace: Bool, sameDisplay: Bool) -> Bool {
        forceShow || !expanded || !visible || !onActiveSpace || !sameDisplay
    }
}
