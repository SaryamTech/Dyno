import Carbon
import CoreGraphics
import Foundation

/// A keyboard shortcut: one key and its modifiers.
public struct KeyCombination: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2), shift = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
    }
    public var key: Int
    public var modifiers: Modifiers
    public init(key: Int, modifiers: Modifiers) { self.key = key; self.modifiers = modifiers }

    public var carbonModifiers: UInt32 {
        var flags = 0
        if modifiers.contains(.control) { flags |= controlKey }
        if modifiers.contains(.option) { flags |= optionKey }
        if modifiers.contains(.shift) { flags |= shiftKey }
        if modifiers.contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }
    public init(key: Int, carbonModifiers flags: Int) {
        var modifiers: Modifiers = []
        if flags & controlKey != 0 { modifiers.insert(.control) }
        if flags & optionKey != 0 { modifiers.insert(.option) }
        if flags & shiftKey != 0 { modifiers.insert(.shift) }
        if flags & cmdKey != 0 { modifiers.insert(.command) }
        self.init(key: key, modifiers: modifiers)
    }

    /// Nothing if the keys include Fn, which a shortcut of Dyno cannot have. Function and arrow keys carry that flag by themselves.
    public init?(key: Int, eventFlags flags: CGEventFlags) {
        guard !flags.contains(.maskSecondaryFn) || Self.functionKeys[key] != nil || (115...126).contains(key) else { return nil }
        var modifiers: Modifiers = []
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        self.init(key: key, modifiers: modifiers)
    }

    public var symbols: [String] {
        [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")].filter { modifiers.contains($0.0) }.map(\.1) + [Self.name(of: key)]
    }
    public var text: String { symbols.joined() }
    /// Without Control, Option or Command a global shortcut would swallow ordinary typing. Function keys are fine alone.
    public var isUsable: Bool { !modifiers.isDisjoint(with: [.control, .option, .command]) || Self.functionKeys[key] != nil }

    private static let functionKeys = [122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"]
    private static let specialKeys = [49: "Space", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down"]

    /// The letter printed on the key in the current keyboard layout.
    private static func name(of key: Int) -> String {
        if let name = specialKeys[key] ?? functionKeys[key] { return name }
        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
            var dead: UInt32 = 0, length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = data.withUnsafeBytes { bytes in
                UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
            }
            let text = String(utf16CodeUnits: characters, count: length).uppercased()
            if status == noErr, !text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty { return text }
        }
        return "Key \(key)"
    }
}

public enum ShortcutConflict: Equatable, Sendable {
    case needsModifier, system, dyno(String)
    public var explanation: String {
        switch self {
        case .needsModifier: return "Add Control, Option or Command."
        case .system: return "macOS already uses this shortcut."
        case .dyno(let owner): return "Already used for \(owner)."
        }
    }
    /// macOS does not reveal shortcuts held by other apps, so only its own and Dyno's can be checked.
    public static func find(_ combination: KeyCombination, own: [String: KeyCombination], system: Set<KeyCombination>) -> ShortcutConflict? {
        if !combination.isUsable { return .needsModifier }
        if system.contains(combination) { return .system }
        return own.filter { $0.value == combination }.keys.min().map { .dyno($0) }
    }
}
