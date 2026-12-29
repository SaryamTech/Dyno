import AppKit
import ApplicationServices

/// The one permission that lets Dyno paste into other apps, move their windows and read their menus.
enum Accessibility {
    static var isAllowed: Bool { AXIsProcessTrusted() }
    /// Shows the macOS request. It is only called when the user starts something that needs it.
    static func request() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
    static func require(for purpose: String) throws {
        guard !isAllowed else { return }
        request()
        throw DynoError("Allow Dyno under Privacy & Security → Accessibility to \(purpose), then try again.")
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] { value(element, attribute) as? [AXUIElement] ?? [] }
    static func text(_ element: AXUIElement, _ attribute: String) -> String { value(element, attribute) as? String ?? "" }
    /// An app that does not answer must not hold Dyno up.
    static func app(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 1)
        return element
    }
}
