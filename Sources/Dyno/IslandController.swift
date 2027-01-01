import AppKit
import DynoCore
import SwiftUI

final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The window of the island.
final class IslandPanel: CuedPanel {
    /// Set while someone has the island open. AppKit gives the keyboard to any visible window that can have it: once the app has started,
    /// when another of its windows closes, after a change of space, display or active app. For a panel like this one it takes the keyboard
    /// from the app in front. So the closed island must not be able to have it.
    var mayTakeKeyboard = false
    var handleKey: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { mayTakeKeyboard }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, handleKey(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func resignKey() {
        if firstResponder !== self { _ = makeFirstResponder(nil) }
        super.resignKey()
    }
}

/// Owns the island's window: where it is, how large it is, when it takes the keyboard and when it makes room for a full-screen app.
@MainActor final class IslandController {
    let panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let store: DynoStore
    private var screen: NSScreen?
    private var wasExpanded = false
    /// The display with the active app, while the island is open there because of a shortcut.
    private var shortcutScreen: NSScreen?
    private var settling: Task<Void, Never>?
    private var swipeTracker = IslandSwipeTracker()
    private var forcedVisibleUntil = Date.distantPast
    private var fullscreenTimer: Timer?
    private var fullscreenLook: Task<Void, Never>?
    private var presentation: NSKeyValueObservation?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var monitors: [Any] = []
    lazy var takeKeyboard: () -> Void = { [panel] in panel.makeKey() }

    init(store: DynoStore, launcher: LauncherServices) {
        self.store = store
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.becomesKeyOnlyIfNeeded = false
        panel.worksWhenModal = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let view = IslandHostingView(rootView: DynoThemedRoot(theme: store.theme, island: true) { IslandView() }
            .environmentObject(store)
            .environmentObject(store.system)
            .environmentObject(store.calendar)
            .environmentObject(store.media)
            .environment(\.launcher, launcher))
        view.sizingOptions = []
        view.focusRingType = .none
        panel.contentView = view
        panel.handleKey = { [weak self] in self?.handleShortcutKey($0) ?? false }
        launcher.openIsland = { [weak self] in self?.show($0) }
        launcher.controller.willShow = { [weak self] in self?.collapse() }
    }

    func start() {
        // The only place that reacts to a change of the island's state.
        store.arranged = { [weak self] in self?.layout() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.layout(animated: false); $0.checkFullscreen() }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { island in
            if island.store.state.preferences.followActiveScreen { island.layout() }
            island.checkFullscreen()
        }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.checkFullscreen() }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.layout(animated: false); $0.store.wake(); $0.checkFullscreen() }
        // An app that hides the menu bar to fill the screen without a space of its own changes these options.
        presentation = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in Task { @MainActor in self?.checkFullscreen() } }
        // For apps that cover the screen without telling anyone.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateFullscreenVisibility() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        fullscreenTimer = timer
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            Task { @MainActor in self?.handleGlobalClick() }
        }) { monitors.append(outside) }
        if let inside = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown, .swipe, .scrollWheel], handler: { [weak self] event in self?.handles(event) == true ? nil : event }) { monitors.append(inside) }
        layout(animated: false)
        panel.orderFrontRegardless()
    }
    func close() {
        store.arranged = {}
        for (center, observer) in observers { center.removeObserver(observer) }
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        observers = []
        monitors = []
        presentation = nil
        fullscreenTimer?.invalidate()
        fullscreenLook?.cancel()
        settling?.cancel()
        panel.orderOut(nil)
    }
    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (IslandController) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { action(self) } } }))
    }

    // MARK: Opening and closing

    func show(_ tab: IslandTab) {
        store.tab = tab
        store.showingControls = false
        open()
    }
    func toggle() { if store.expanded { collapse() } else { open() } }
    func shortcutPressed(forceShow: Bool) {
        guard let requested = activeApplicationScreen() else { return }
        let shouldExpand = IslandShortcutPolicy.shouldExpand(
            forceShow: forceShow,
            expanded: store.expanded,
            visible: panel.isVisible && panel.occlusionState.contains(.visible),
            onActiveSpace: panel.isOnActiveSpace,
            sameDisplay: screen?.displayID == requested.displayID
        )
        guard shouldExpand else { collapse(); return }
        shortcutScreen = requested
        open()
    }
    private func open() {
        forcedVisibleUntil = Date().addingTimeInterval(10)
        checkFullscreen(after: 10.1)
        guard store.expanded else { store.expanded = true; return }
        layout()
        panel.orderFrontRegardless()
        useKeyboard()
    }
    private func useKeyboard() {
        panel.mayTakeKeyboard = true
        takeKeyboard()
        if panel.firstResponder !== panel { _ = panel.makeFirstResponder(nil) }
    }
    func collapse() {
        guard store.expanded, panel.attachedSheet == nil else { return }
        store.expanded = false
    }
    /// Only dismisses when a global click lands genuinely outside the island and its owned panels.
    func shouldCollapseOnGlobalClick(at point: CGPoint = NSEvent.mouseLocation) -> Bool {
        guard store.expanded, panel.attachedSheet == nil else { return false }
        if store.metrics.frame.contains(point) { return false }
        if NSColorPanel.shared.isVisible, NSColorPanel.shared.frame.contains(point) { return false }
        return true
    }
    private func handleGlobalClick() {
        guard shouldCollapseOnGlobalClick() else { return }
        collapse()
    }
    private func navigateTabs(_ direction: Int) {
        let tabs = store.visibleTabs
        guard !tabs.isEmpty else { return }
        store.tab = tabs[((tabs.firstIndex(of: store.tab) ?? 0) + direction + tabs.count) % tabs.count]
    }
    /// Handles bidirectional Command+1..5 tab navigation (and Option+1..4 Focus sub-tabs) inside the expanded island.
    func handleShortcutKey(_ event: NSEvent) -> Bool {
        guard store.expanded, !store.needsOnboarding, panel.attachedSheet == nil else { return false }
        let combination = KeyCombination(event)
        if combination.modifiers == .command, let index = Key.digits.firstIndex(of: combination.key) {
            let tabs = store.visibleTabs
            guard tabs.indices.contains(index) else { return false }
            let target = tabs[index]
            if target == .overview { store.showingControls = false }
            store.tab = target
            if panel.firstResponder !== panel { _ = panel.makeFirstResponder(nil) }
            return true
        }
        // Command+[ and Command+] also cycle island tabs cleanly.
        if combination.modifiers == .command, combination.key == 33 || combination.key == 30 {
            navigateTabs(combination.key == 33 ? -1 : 1)
            return true
        }
        // Option+1..4 switches Focus sub-views (Focus, Breaks, Timers, Stopwatch) when on the Focus tab.
        if store.tab == .focus, combination.modifiers == .option, let index = Key.digits.firstIndex(of: combination.key) {
            let subtabs = FocusSubtab.allCases
            guard subtabs.indices.contains(index) else { return false }
            store.focusSubtab = subtabs[index]
            return true
        }
        return false
    }
    /// Swipes between tabs, Command+1..5 shortcuts, and Escape. A click into the open island makes it ready for the keyboard and goes on to what was clicked.
    private func handles(_ event: NSEvent) -> Bool {
        guard event.window === panel, store.expanded else { return false }
        if event.type == .leftMouseDown {
            panel.mayTakeKeyboard = true
            return false
        }
        if event.type == .keyDown {
            if handleShortcutKey(event) { return true }
            guard event.keyCode == Key.escape, panel.attachedSheet == nil else { return false }
            collapse()
            return true
        }
        guard !store.needsOnboarding else { return false }
        if event.type == .swipe {
            guard abs(event.deltaX) > abs(event.deltaY) else { return false }
            navigateTabs(event.deltaX > 0 ? -1 : 1)
            return true
        }
        guard event.type == .scrollWheel else { return false }
        // Keep momentum tracking vertical velocity so rapid repeat flicks in tall pages never stall, and never swallow momentum or nested horizontal scrollers.
        if !event.momentumPhase.isEmpty {
            _ = swipeTracker.consume(horizontal: event.scrollingDeltaX, vertical: event.scrollingDeltaY, timestamp: event.timestamp, momentum: true)
            return false
        }
        guard !isOverHorizontalScrollView(event) else { return false }
        let phase = event.phase
        let boundary = phase.contains(.mayBegin) || phase.contains(.began) || phase.contains(.ended) || phase.contains(.cancelled)
        let direction = swipeTracker.consume(
            horizontal: event.scrollingDeltaX, vertical: event.scrollingDeltaY,
            timestamp: event.timestamp, began: phase.contains(.began) || phase.contains(.mayBegin),
            ended: phase.contains(.ended) || phase.contains(.cancelled),
            momentum: false, phased: !phase.isEmpty)
        if let direction { navigateTabs(direction); return true }
        // Never swallow gesture boundaries or vertical/undecided scrolls; NSScrollView needs the intact phase stream.
        return !boundary && swipeTracker.isHorizontal
    }
    private func isOverHorizontalScrollView(_ event: NSEvent) -> Bool {
        var view = panel.contentView?.hitTest(event.locationInWindow)
        while let current = view {
            if let scroll = current as? NSScrollView, let document = scroll.documentView,
               document.frame.width > scroll.contentView.bounds.width + 2 {
                return true
            }
            view = current.superview
        }
        return false
    }

    // MARK: Place and size

    private func targetScreen() -> NSScreen? {
        if store.expanded, let shortcutScreen, let connected = NSScreen.screens.first(where: { $0.displayID == shortcutScreen.displayID }) { return connected }
        if store.state.preferences.followActiveScreen {
            return NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        }
        let id = store.state.preferences.screenID
        return NSScreen.screens.first { $0.displayID == id } ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    }
    private func layout(animated: Bool = true) {
        let opens = store.expanded && !wasExpanded
        wasExpanded = store.expanded
        let appearance = store.state.preferences.appearance.nsAppearance
        if panel.appearance?.name != appearance?.name { panel.appearance = appearance }
        if !store.expanded {
            shortcutScreen = nil
            panel.mayTakeKeyboard = false
            if panel.firstResponder !== panel { _ = panel.makeFirstResponder(nil) }
            if panel.isKeyWindow { panel.resignKey() }
        }
        guard let selected = targetScreen() else { return }
        screen = selected
        let notchWidth: CGFloat
        if selected.safeAreaInsets.top > 0, let left = selected.auxiliaryTopLeftArea, let right = selected.auxiliaryTopRightArea {
            notchWidth = max(0, selected.frame.width - left.width - right.width)
        } else { notchWidth = 0 }
        let metrics = IslandMetrics.make(
            screen: selected.frame, visibleHeight: selected.visibleFrame.height,
            physicalNotchWidth: notchWidth, safeTop: selected.safeAreaInsets.top,
            floating: store.state.preferences.floating, compactWidth: CGFloat(store.state.preferences.islandWidth),
            expanded: store.expanded, hovering: store.hovering,
            hasClock: store.nextTimer != nil || store.state.focus.clock.isRunning || store.eyeBreak.isWarning,
            layout: store.islandLayout
        )
        if store.metrics != metrics || !animated { move(to: metrics, animated: animated && !reduceMotion && panel.isVisible) }
        if opens {
            panel.orderFrontRegardless()
            useKeyboard()
        }
    }
    private func move(to metrics: IslandMetrics, animated: Bool) {
        settling?.cancel()
        guard animated else {
            if store.metrics != metrics { store.metrics = metrics }
            place(metrics.frame, display: true)
            return
        }
        // The window takes its largest size at once and the shape moves inside it. Clicks go through the clear part.
        place(IslandMetrics.window(holding: panel.frame, and: metrics.frame), display: false)
        store.metrics = metrics
        settling = Task { [weak self] in
            // Settles slightly after the closing glass pane removes itself so teardown and resize do not collide on one frame.
            try? await Task.sleep(for: .seconds(IslandMotion.duration + 0.14))
            if !Task.isCancelled { self?.place(metrics.frame, display: false) }
        }
    }
    private var reduceMotion: Bool { store.state.preferences.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Settles the content in the new window first, so that a following animation starts from the right place.
    private func place(_ frame: CGRect, display: Bool = false) {
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: display)
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    // MARK: Full-screen apps

    private func activeApplicationScreen() -> NSScreen? {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != ProcessInfo.processInfo.processIdentifier,
           let rect = Self.windows().first(where: { $0.pid == pid })?.frame {
            let intersecting = NSScreen.screens.map { screen in (screen, CGDisplayBounds(screen.displayID).intersection(rect)) }
                .filter { !$0.1.isNull && $0.1.width > 0 && $0.1.height > 0 }
            if let best = intersecting.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height }) { return best.0 }
        }
        return NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? targetScreen()
    }
    /// The ordinary windows on the screen, front to back.
    nonisolated private static func windows() -> [(pid: pid_t, frame: CGRect)] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { item in
            guard item[kCGWindowLayer as String] as? Int == 0, let pid = item[kCGWindowOwnerPID as String] as? Int,
                  let bounds = item[kCGWindowBounds as String] as? [String: CGFloat], let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return (pid_t(pid), frame)
        }
    }
    /// Looks now and once more when the change of space has come to rest. A window may still be growing during the first look.
    private func checkFullscreen(after delay: TimeInterval = 0.8) {
        updateFullscreenVisibility()
        fullscreenLook = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.updateFullscreenVisibility() }
        }
    }
    private var mayHide: Bool { store.state.preferences.hideInFullscreen && !store.expanded && Date() > forcedVisibleUntil }
    private var needsFullscreenCheck: Bool {
        mayHide || (store.state.preferences.eyeBreak.enabled && store.state.preferences.eyeBreak.smartPauseInFullscreen)
    }
    private func updateFullscreenVisibility() {
        fullscreenLook?.cancel()
        if !mayHide, !panel.isVisible { panel.orderFrontRegardless() }
        guard let screen, needsFullscreenCheck else {
            store.inFullscreenApp = false
            return
        }
        let display = CGDisplayBounds(screen.displayID), own = ProcessInfo.processInfo.processIdentifier
        Task { [weak self] in
            // Listing the windows takes a few milliseconds, more with many open.
            let covered = await Task.detached(priority: .utility) {
                Self.windows().contains { $0.pid != own && abs($0.frame.minX - display.minX) < 2 && abs($0.frame.minY - display.minY) < 2 && $0.frame.width >= display.width - 2 && $0.frame.height >= display.height - 2 }
            }.value
            guard let self else { return }
            self.store.inFullscreenApp = covered
            guard self.mayHide else { return }
            if covered { panel.orderOut(nil) } else if !panel.isVisible { panel.orderFrontRegardless() }
        }
    }
}

extension NSScreen {
    var displayID: UInt32 { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
}
