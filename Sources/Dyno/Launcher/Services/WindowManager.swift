import AppKit
import DynoCore

struct OpenWindow: Identifiable {
    var id: String
    var app: NSRunningApplication
    var title: String
    var element: AXUIElement
}

/// Moves, finds and restores windows of other apps through the Accessibility interface.
@MainActor final class WindowManager {
    private var last: (window: AXUIElement, placement: WindowTile, times: Int, frame: CGRect)?
    private var original: [(window: AXUIElement, frame: CGRect)] = []

    /// Usable areas with a top-left origin, in the order macOS lists the displays.
    private var areas: [CGRect] {
        let primary = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map { CGRect(x: $0.visibleFrame.minX, y: primary - $0.visibleFrame.maxY, width: $0.visibleFrame.width, height: $0.visibleFrame.height) }
    }
    private func display(of frame: CGRect) -> Int {
        let areas = areas
        func overlap(_ area: CGRect) -> CGFloat { let part = area.intersection(frame); return part.isNull ? 0 : part.width * part.height }
        return areas.indices.max { overlap(areas[$0]) < overlap(areas[$1]) } ?? 0
    }

    func frame(of window: AXUIElement) -> CGRect? {
        guard let position = Accessibility.value(window, kAXPositionAttribute), let size = Accessibility.value(window, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: point, size: extent)
    }
    private func setFrame(_ frame: CGRect, of window: AXUIElement) throws {
        var point = frame.origin, size = frame.size
        guard let position = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size) else { return }
        // Size, position, size: a window may refuse a size until it has moved to the other display.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        if moved != .success { throw DynoError("This window cannot be moved.") }
    }
    private func focusedWindow() throws -> AXUIElement {
        try Accessibility.require(for: "arrange windows")
        guard let app = NSWorkspace.shared.frontmostApplication, let window = Accessibility.element(Accessibility.app(app.processIdentifier), kAXFocusedWindowAttribute) else { throw DynoError("The app in front has no window to arrange.") }
        return window
    }
    private func remember(_ window: AXUIElement, _ frame: CGRect) {
        guard !original.contains(where: { CFEqual($0.window, window) }) else { return }
        original.append((window, frame))
        if original.count > 40 { original.removeFirst() }
    }

    func place(_ placement: WindowTile, gap: Int) throws {
        let window = try focusedWindow()
        guard let frame = frame(of: window) else { throw DynoError("This window cannot be moved.") }
        var times = 0
        if let last, CFEqual(last.window, window), last.placement == placement, abs(last.frame.minX - frame.minX) < 3, abs(last.frame.width - frame.width) < 3 { times = last.times + 1 }
        remember(window, frame)
        let area = areas[display(of: frame)]
        try setFrame(placement.following(repeated: times).frame(of: frame, in: area, gap: CGFloat(gap)), of: window)
        last = (window, placement, times, self.frame(of: window) ?? frame)
    }
    func restore() throws {
        let window = try focusedWindow()
        guard let index = original.firstIndex(where: { CFEqual($0.window, window) }) else { throw DynoError("Dyno has not moved this window.") }
        try setFrame(original.remove(at: index).frame, of: window)
        last = nil
    }
    func moveToNextDisplay() throws {
        let window = try focusedWindow(), areas = areas
        guard areas.count > 1 else { throw DynoError("Only one display is connected.") }
        guard let frame = frame(of: window) else { throw DynoError("This window cannot be moved.") }
        remember(window, frame)
        let current = display(of: frame)
        try setFrame(WindowGeometry.move(frame, from: areas[current], to: areas[(current + 1) % areas.count]), of: window)
    }

    /// `arrived` gets the windows found so far, each time another app has answered.
    @discardableResult func openWindows(arrived: ([OpenWindow]) -> Void = { _ in }) async -> [OpenWindow] {
        guard Accessibility.isAllowed else { return [] }
        return await Self.gather(from: NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }, read: Self.windows, arrived: arrived)
    }
    /// Asks all apps at the same time, away from the main thread. An app that does not answer holds back only its own windows.
    static func gather<App, Found>(from apps: [App], read: @escaping (App) -> [Found], arrived: ([Found]) -> Void) async -> [Found] {
        var answers = [[Found]](repeating: [], count: apps.count)
        await withTaskGroup(of: (Int, [Found]).self) { group in
            for (index, app) in apps.enumerated() {
                group.addTask { await withCheckedContinuation { done in DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: (index, read(app))) } } }
            }
            for await (index, found) in group {
                answers[index] = found
                if !found.isEmpty, !Task.isCancelled { arrived(answers.flatMap { $0 }) }
            }
        }
        return answers.flatMap { $0 }
    }
    nonisolated private static func windows(of app: NSRunningApplication) -> [OpenWindow] {
        Accessibility.elements(Accessibility.app(app.processIdentifier), kAXWindowsAttribute).enumerated().compactMap { index, window in
            guard Accessibility.text(window, kAXSubroleAttribute) != kAXUnknownSubrole else { return nil }
            let title = Accessibility.text(window, kAXTitleAttribute)
            return OpenWindow(id: "window:\(app.processIdentifier):\(index):\(title)", app: app, title: title, element: window)
        }
    }
    func focus(_ window: OpenWindow) {
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        window.app.activate()
    }
    func close(_ window: OpenWindow) throws {
        guard let button = Accessibility.element(window.element, kAXCloseButtonAttribute), AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { throw DynoError("This window cannot be closed from here.") }
    }

    func capture(name: String) async throws -> WindowLayout {
        try Accessibility.require(for: "save a window layout")
        let areas = areas
        let windows = await openWindows().compactMap { window -> WindowLayout.Window? in
            guard let bundle = window.app.bundleIdentifier, !window.app.isHidden, (Accessibility.value(window.element, kAXMinimizedAttribute) as? Bool) != true, let frame = frame(of: window.element) else { return nil }
            let display = display(of: frame)
            return .init(bundle: bundle, title: window.title, display: display, share: WindowGeometry.share(of: frame, in: areas[display]))
        }
        guard !windows.isEmpty else { throw DynoError("There are no open windows to save.") }
        return WindowLayout(name: name, windows: windows)
    }
    /// Opens missing apps, then puts each saved window back. Returns how many windows could not be placed.
    func apply(_ layout: WindowLayout) async throws -> Int {
        try Accessibility.require(for: "restore a window layout")
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var started = false
        for bundle in Set(layout.windows.map(\.bundle)).subtracting(running) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { continue }
            try? await Workspace.openApp(url, activates: false)
            started = true
        }
        if started { try await Task.sleep(for: .seconds(1.5)) }
        let areas = areas
        var available = await openWindows()
        var missing = 0
        for saved in layout.windows {
            // The same title is best; any other window of the app is the next choice.
            guard let index = available.firstIndex(where: { $0.app.bundleIdentifier == saved.bundle && $0.title == saved.title }) ?? available.firstIndex(where: { $0.app.bundleIdentifier == saved.bundle }), !areas.isEmpty else { missing += 1; continue }
            let window = available.remove(at: index)
            AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            do { try setFrame(WindowGeometry.frame(for: saved.share, in: areas[min(saved.display, areas.count - 1)]), of: window.element) } catch { missing += 1 }
        }
        return missing
    }
}

struct MenuCommand: Identifiable {
    var id: String
    var title, path, shortcut: String
    var element: AXUIElement
    var search: SearchEntry
}

/// Reads the menu bar of the app in front.
enum MenuReader {
    static func commands(of pid: pid_t) -> [MenuCommand] {
        guard let bar = Accessibility.element(Accessibility.app(pid), kAXMenuBarAttribute) else { return [] }
        var found: [MenuCommand] = []
        func walk(_ element: AXUIElement, _ path: [String]) {
            guard path.count < 6, found.count < 3000 else { return }
            for item in Accessibility.elements(element, kAXChildrenAttribute) {
                let title = Accessibility.text(item, kAXTitleAttribute)
                let children = Accessibility.elements(item, kAXChildrenAttribute)
                if let menu = children.first { walk(menu, title.isEmpty ? path : path + [title]); continue }
                guard !title.isEmpty, !path.isEmpty, Accessibility.value(item, kAXEnabledAttribute) as? Bool == true else { continue }
                let trail = path.joined(separator: " › ")
                found.append(MenuCommand(id: "menu:\(trail):\(title):\(found.count)", title: title, path: trail, shortcut: shortcut(item), element: item, search: SearchEntry(title: title, keywords: path)))
            }
        }
        // The first menu is the Apple menu, which is the same in every app.
        for menu in Accessibility.elements(bar, kAXChildrenAttribute).dropFirst() { if let first = Accessibility.elements(menu, kAXChildrenAttribute).first { walk(first, [Accessibility.text(menu, kAXTitleAttribute)]) } }
        return found
    }
    private static func shortcut(_ item: AXUIElement) -> String {
        let key = Accessibility.text(item, kAXMenuItemCmdCharAttribute)
        guard !key.trimmingCharacters(in: .controlCharacters).isEmpty else { return "" }
        let flags = Accessibility.value(item, kAXMenuItemCmdModifiersAttribute) as? Int ?? 0
        return (flags & 4 != 0 ? "⌃" : "") + (flags & 2 != 0 ? "⌥" : "") + (flags & 1 != 0 ? "⇧" : "") + (flags & 8 == 0 ? "⌘" : "") + key
    }
}
