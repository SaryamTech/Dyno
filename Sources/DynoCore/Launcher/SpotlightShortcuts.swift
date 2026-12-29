import CoreGraphics
import Foundation

/// The two shortcuts macOS keeps for Spotlight, with the numbers macOS gives them.
public enum SpotlightShortcut: Int, CaseIterable, Codable, Sendable { case search = 64, finderWindow = 65 }

/// What Dyno needs to know and change about them. The tests use a stand-in.
public protocol SystemHotkeys {
    /// The keys set on this Mac, also while the shortcut is off.
    func combination(of shortcut: SpotlightShortcut) -> KeyCombination?
    func isOn(_ shortcut: SpotlightShortcut) -> Bool
    func set(_ shortcut: SpotlightShortcut, on: Bool)
    /// The user switched it off in System Settings.
    func isSavedAsOff(_ shortcut: SpotlightShortcut) -> Bool
}

/// The window server's own switch for each shortcut. It lasts until logout and leaves the user's saved keyboard settings alone.
///
/// These calls are not public. Apple's Keyboard settings use the same ones. If macOS no longer has them, there is no instance.
public struct WindowServerHotkeys: SystemHotkeys {
    private typealias Value = @convention(c) (UInt32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> CGError
    private typealias Enabled = @convention(c) (UInt32) -> Bool
    private typealias SetEnabled = @convention(c) (UInt32, Bool) -> CGError
    private let value: Value, enabled: Enabled, setEnabled: SetEnabled

    public init?() {
        guard let library = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let value = dlsym(library, "CGSGetSymbolicHotKeyValue"), let enabled = dlsym(library, "CGSIsSymbolicHotKeyEnabled"),
              let setEnabled = dlsym(library, "CGSSetSymbolicHotKeyEnabled") else { return nil }
        self.value = unsafeBitCast(value, to: Value.self)
        self.enabled = unsafeBitCast(enabled, to: Enabled.self)
        self.setEnabled = unsafeBitCast(setEnabled, to: SetEnabled.self)
    }
    public func combination(of shortcut: SpotlightShortcut) -> KeyCombination? {
        var character: UInt16 = 0, key: UInt16 = 0, flags: UInt32 = 0
        guard value(UInt32(shortcut.rawValue), &character, &key, &flags) == .success, key != .max else { return nil }
        return KeyCombination(key: Int(key), eventFlags: CGEventFlags(rawValue: UInt64(flags)))
    }
    public func isOn(_ shortcut: SpotlightShortcut) -> Bool { enabled(UInt32(shortcut.rawValue)) }
    public func set(_ shortcut: SpotlightShortcut, on: Bool) { _ = setEnabled(UInt32(shortcut.rawValue), on) }
    public func isSavedAsOff(_ shortcut: SpotlightShortcut) -> Bool {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        let saved = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any]
        return ((saved?[String(shortcut.rawValue)] as? [String: Any])?["enabled"] as? NSNumber)?.boolValue == false
    }
}

/// One running copy of Dyno. The start time tells it from a later process with the same number.
public struct RunningCopy: Codable, Equatable, Sendable {
    public var process: Int32
    public var started: UInt64
    public init(process: Int32, started: UInt64) { self.process = process; self.started = started }
    public init?(process: Int32) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        self.init(process: process, started: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
    }
    public var isRunning: Bool { RunningCopy(process: process) == self }
}

/// Which Spotlight shortcuts are off because of Dyno, and for which running copies.
///
/// All copies share one small file, because they share the shortcuts. It is written before a shortcut goes off and cleared after it
/// is back on, so whoever comes next, after a crash too, knows what is left to undo. A shortcut that was already off is never in it.
public struct SpotlightClaims {
    private struct Claim: Codable, Equatable { var copy: RunningCopy; var shortcuts: Set<SpotlightShortcut> }
    private struct Record: Codable, Equatable { var turnedOff: Set<SpotlightShortcut> = []; var claims: [Claim] = [] }

    /// Outside the data folder, which a test copy has for itself.
    public static let sharedFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("com.Saryam.Dyno.shortcuts/spotlight.json")

    private let system: SystemHotkeys
    private let file: URL
    private let isRunning: (RunningCopy) -> Bool

    public init(system: SystemHotkeys, file: URL = sharedFile, isRunning: @escaping (RunningCopy) -> Bool = \.isRunning) {
        self.system = system; self.file = file; self.isRunning = isRunning
    }

    /// Spotlight's shortcuts with these keys.
    public func matches(_ combination: KeyCombination?) -> Set<SpotlightShortcut> {
        guard let combination else { return [] }
        return Set(SpotlightShortcut.allCases.filter { system.combination(of: $0) == combination })
    }
    /// The ones that respond, or would without Dyno. What the user switched off is not among them.
    public func clashes(with combination: KeyCombination?) -> Set<SpotlightShortcut> {
        let matches = matches(combination)
        guard !matches.isEmpty else { return [] }
        let ours = (try? withRecord(create: false) { $0.turnedOff }) ?? []
        return matches.filter { system.isOn($0) || ours.contains($0) && !system.isSavedAsOff($0) }
    }

    /// Sets what one copy needs to be off, and puts everything back that no running copy needs any longer.
    /// Returns false if a shortcut could not be switched off.
    @discardableResult public func update(_ copy: RunningCopy, needs: Set<SpotlightShortcut>) throws -> Bool {
        try withRecord(create: !needs.isEmpty) { record in
            record.claims.removeAll { $0.copy == copy || !isRunning($0.copy) }
            if !needs.isEmpty { record.claims.append(Claim(copy: copy, shortcuts: needs)) }
            let needed = record.claims.reduce(into: Set()) { $0.formUnion($1.shortcuts) }
            for shortcut in SpotlightShortcut.allCases {
                if needed.contains(shortcut) {
                    guard system.isOn(shortcut) else { continue }
                    record.turnedOff.insert(shortcut)
                } else if record.turnedOff.contains(shortcut) {
                    if !system.isSavedAsOff(shortcut) { system.set(shortcut, on: true) }
                    if system.isOn(shortcut) || system.isSavedAsOff(shortcut) { record.turnedOff.remove(shortcut) }
                }
            }
            return needed
        } then: { needed in
            for shortcut in needed where system.isOn(shortcut) { system.set(shortcut, on: false) }
            return !needed.contains { system.isOn($0) }
        } ?? true
    }

    /// Reads the file, lets `change` work on it, writes it, then does what must not happen before it is written. One copy at a time.
    private func withRecord<Value, Result>(create: Bool, _ change: (inout Record) -> Value, then finish: (Value) -> Result) throws -> Result? {
        if create { try DynoFolders.preparePrivate(file.deletingLastPathComponent()) }
        let descriptor = open(file.path, O_RDWR | O_CLOEXEC | (create ? O_CREAT : 0), 0o600)
        guard descriptor >= 0 else {
            if !create, errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard flock(descriptor, LOCK_EX) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { flock(descriptor, LOCK_UN) }
        let stored = try handle.readToEnd() ?? Data()
        // Only Dyno writes this file. If it is damaged, both shortcuts may be off because of Dyno.
        let before = stored.isEmpty ? Record() : try? JSONDecoder().decode(Record.self, from: stored)
        var record = before ?? Record(turnedOff: Set(SpotlightShortcut.allCases))
        let value = change(&record)
        if record != before {
            let data = record == Record() ? Data() : try JSONEncoder().encode(record)
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: data)
            try handle.truncate(atOffset: UInt64(data.count))
        }
        return finish(value)
    }
    private func withRecord<Value>(create: Bool, _ read: (inout Record) -> Value) throws -> Value? { try withRecord(create: create, read) { $0 } }
}
