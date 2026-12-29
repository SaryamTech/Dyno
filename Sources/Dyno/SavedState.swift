import DynoCore
import Foundation

struct ChecklistItem: Codable, Identifiable {
    var id = UUID()
    var title: String
    var done = false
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

struct WeatherCache: Codable {
    var forecast: WeatherForecast
    var fetchedAt: Date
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
    var locations: [WeatherLocation] = []
    var selectedLocationID: Int?
    var weatherCache: [String: WeatherCache] = [:]
    var launchers: [Launcher] = []

    init() {}

    /// A missing field takes its default, so files from any earlier version load. A field that is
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
        locations = try read(.locations, locations)
        selectedLocationID = try values.decodeIfPresent(Int.self, forKey: .selectedLocationID)
        // Forecasts can always be fetched again, so a damaged cache is not worth refusing the file for.
        weatherCache = (try? read(.weatherCache, weatherCache)) ?? [:]
        launchers = try read(.launchers, launchers)
    }
}
