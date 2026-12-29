import DynoCore

/// Stands in for the window server and the user's keyboard settings. All copies in a test share one, as they do on a Mac.
final class StandInHotkeys: SystemHotkeys {
    var keys: [SpotlightShortcut: KeyCombination] = [.search: KeyCombination(key: 49, modifiers: [.command]), .finderWindow: KeyCombination(key: 49, modifiers: [.command, .option])]
    var on: Set<SpotlightShortcut> = [.search, .finderWindow]
    var savedAsOff: Set<SpotlightShortcut> = []
    var refuses = false
    /// Everything that was changed, in order.
    var changes: [String] = []
    func combination(of shortcut: SpotlightShortcut) -> KeyCombination? { keys[shortcut] }
    func isOn(_ shortcut: SpotlightShortcut) -> Bool { on.contains(shortcut) }
    func set(_ shortcut: SpotlightShortcut, on: Bool) {
        changes.append("\(shortcut) \(on ? "on" : "off")")
        if !refuses { if on { self.on.insert(shortcut) } else { self.on.remove(shortcut) } }
    }
    func isSavedAsOff(_ shortcut: SpotlightShortcut) -> Bool { savedAsOff.contains(shortcut) }
}
