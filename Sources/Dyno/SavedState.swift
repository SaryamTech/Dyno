import DynoCore
import Foundation

struct ChecklistItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var dueAt: Date?

    init(id: UUID = UUID(), title: String, done: Bool = false, dueAt: Date? = nil) {
        self.id = id
        self.title = title
        self.done = done
        self.dueAt = dueAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try values.decode(String.self, forKey: .title)
        done = try values.decodeIfPresent(Bool.self, forKey: .done) ?? false
        dueAt = try values.decodeIfPresent(Date.self, forKey: .dueAt)
    }
}

struct ShelfItem: Codable, Identifiable {
    var id = UUID()
    var filename: String
    var storedName: String
}

struct Launcher: Codable, Identifiable {
    var id = UUID()
    var title: String
    var url: String
}

struct SavedState: Codable {
    var version = 1
    var preferences = Preferences()
    var timers: [Countdown] = []
    var focus = FocusEngine()
    var stopwatch = Stopwatch()
    var notes = ""
    var checklist: [ChecklistItem] = []
    var shelf: [ShelfItem] = []
    var launchers: [Launcher] = []

    init() {}

    /// A missing field takes its default, so files from any earlier version load cleanly. A field that is
    /// present but damaged still throws, because the store then keeps the original file untouched.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) throws -> Value {
            try values.decodeIfPresent(Value.self, forKey: key) ?? fallback
        }
        version = try read(.version, version)
        preferences = try read(.preferences, preferences)
        timers = try read(.timers, timers)
        focus = try read(.focus, focus)
        stopwatch = try read(.stopwatch, stopwatch)
        notes = try read(.notes, notes)
        checklist = try read(.checklist, checklist)
        shelf = try read(.shelf, shelf)
        launchers = try read(.launchers, launchers)
    }
}
