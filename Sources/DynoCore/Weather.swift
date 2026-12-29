import Foundation

public struct WeatherLocation: Codable, Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var country: String?
    public var admin1: String?
    public var timeZoneIdentifier: String?
    public var subtitle: String { [admin1, country].compactMap { $0 }.joined(separator: ", ") }
    public init(id: Int, name: String, latitude: Double, longitude: Double, country: String? = nil, admin1: String? = nil, timeZoneIdentifier: String? = nil) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.country = country
        self.admin1 = admin1
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    public static func stableIdentifier(latitude: Double, longitude: Double) -> Int? {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        let latitudePart = Int(((latitude + 90) * 100_000).rounded())
        let longitudePart = Int(((longitude + 180) * 100_000).rounded())
        return -(latitudePart * 36_000_001 + longitudePart + 1)
    }
}

public enum WeatherCondition: String, Sendable {
    case clear, cloudy, fog, rain, snow, storm, unknown
    public init(code: Int) {
        switch code {
        case 0, 1: self = .clear
        case 2, 3: self = .cloudy
        case 45, 48: self = .fog
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        case 51...67, 80...82: self = .rain
        default: self = .unknown
        }
    }
    public var label: String { rawValue.capitalized }
    public func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case .cloudy: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .fog: return "cloud.fog.fill"
        case .rain: return "cloud.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .storm: return "cloud.bolt.rain.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

public struct WeatherForecast: Codable, Sendable {
    public struct Current: Codable, Sendable {
        public var time: String
        public var temperature_2m: Double
        public var apparent_temperature: Double?
        public var relative_humidity_2m: Double
        public var is_day: Int
        public var weather_code: Int
        public var wind_speed_10m: Double
        public var summary: String?
    }
    public struct Hourly: Codable, Sendable {
        public var time: [String]
        public var temperature_2m: [Double]
        public var weather_code: [Int]
        public var precipitation_probability: [Double]?
        public var precipitation_amount: [Double?]?
        public var precipitation_period_hours: [Int]?
        public var daylight: [Bool]?
        public var epoch: [TimeInterval]?
    }
    public struct Daily: Codable, Sendable {
        public var time: [String]
        public var weather_code: [Int]
        public var temperature_2m_max: [Double]
        public var temperature_2m_min: [Double]
    }
    public var current: Current
    public var hourly: Hourly
    public var daily: Daily
    public var timezone: String
    public var provider: String?
    public var attribution: WeatherProviderAttribution?
    public var updatedAt: Date?
    public var condition: WeatherCondition { .init(code: current.weather_code) }
}

public struct WeatherProviderAttribution: Codable, Sendable {
    public var serviceName: String
    public var legalPageURL: URL
    public var licenseURL: URL?
}

