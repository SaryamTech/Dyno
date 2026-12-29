import AppKit
import Carbon
import DynoCore

/// Every global shortcut of the app goes through here, so Dyno can tell when two of its own would clash.
@MainActor final class HotkeyCenter {
    private struct Entry { var number: UInt32; var combination: KeyCombination; var owner: String; var reference: EventHotKeyRef?; var action: () -> Void }
    private static let signature: OSType = 0x44594E4F // “DYNO”
    private var entries: [String: Entry] = [:]
    private var nextNumber: UInt32 = 1
    private var handler: EventHandlerRef?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID(signature: 0, id: 0)
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier) == noErr,
                  identifier.signature == HotkeyCenter.signature else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(context).takeUnretainedValue()
            // Carbon delivers these on the main thread.
            MainActor.assumeIsolated { center.entries.values.first { $0.number == identifier.id }?.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Replaces whatever is registered under the same name. Returns false when macOS refuses.
    @discardableResult func set(_ name: String, owner: String, to combination: KeyCombination, action: @escaping () -> Void) -> Bool {
        remove(name)
        var reference: EventHotKeyRef?
        let number = nextNumber
        nextNumber += 1
        let status = RegisterEventHotKey(UInt32(combination.key), combination.carbonModifiers, EventHotKeyID(signature: Self.signature, id: number), GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }
        entries[name] = Entry(number: number, combination: combination, owner: owner, reference: reference, action: action)
        return true
    }
    func remove(_ name: String) {
        if let reference = entries.removeValue(forKey: name)?.reference { UnregisterEventHotKey(reference) }
    }
    func removeAll(prefix: String) { for name in entries.keys where name.hasPrefix(prefix) { remove(name) } }

    func conflict(_ combination: KeyCombination, for name: String, ignoringSystem: Bool = false) -> ShortcutConflict? {
        let own = Dictionary(entries.filter { $0.key != name }.map { ($0.value.owner, $0.value.combination) }) { first, _ in first }
        return ShortcutConflict.find(combination, own: own, system: ignoringSystem ? [] : Self.systemShortcuts())
    }
    private static func systemShortcuts() -> Set<KeyCombination> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled] as? Bool == true, let key = entry[kHISymbolicHotKeyCode] as? Int, let flags = entry[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return KeyCombination(key: key, carbonModifiers: flags)
        })
    }
}
