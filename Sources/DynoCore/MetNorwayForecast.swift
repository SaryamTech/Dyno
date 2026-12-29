import Foundation

public enum MetNorwayForecast {
    private struct Payload: Decodable {
        var properties: Properties
        struct Properties: Decodable { var meta: Metadata; var timeseries: [Record] }
        struct Metadata: Decodable { var updated_at: String; var units: [String: String] }
        struct Record: Decodable { var time: String; var data: Values }
        struct Values: Decodable {
            var instant: Instant
            var next_1_hours: Period?
            var next_6_hours: Period?
            var next_12_hours: Period?
        }
        struct Instant: Decodable { var details: Details }
        struct Details: Decodable { var air_temperature: Double; var relative_humidity: Double; var wind_speed: Double }
        struct Period: Decodable { var summary: Summary; var details: Precipitation }
        struct Summary: Decodable { var symbol_code: String }
        struct Precipitation: Decodable { var precipitation_amount: Double? }
    }

    public static func decode(_ data: Data, location: WeatherLocation, timeZoneIdentifier: String, now: Date = Date()) throws -> WeatherForecast {
        let payload = try JSONDecoder().decode(Payload.self, from: data).properties
        guard payload.meta.units["air_temperature"] == "celsius", payload.meta.units["wind_speed"] == "m/s", payload.meta.units["relative_humidity"] == "%", payload.meta.units["precipitation_amount"] == "mm", let zone = TimeZone(identifier: timeZoneIdentifier) else { throw URLError(.cannotParseResponse) }
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ text: String) -> Date? { iso.date(from: text) ?? fractional.date(from: text) }
        let records = payload.timeseries.compactMap { record -> (Date, Payload.Record)? in date(record.time).map { ($0, record) } }.sorted { $0.0 < $1.0 }
        guard !records.isEmpty, let updatedAt = date(payload.meta.updated_at) else { throw URLError(.cannotParseResponse) }
        let current = records.last(where: { $0.0 <= now }) ?? records[0]
        guard now.timeIntervalSince(current.0) < 21600, current.0.timeIntervalSince(now) < 7200,
              records.allSatisfy({ item in
                  let value = item.1.data.instant.details
                  return (-150...100).contains(value.air_temperature) && (0...100).contains(value.relative_humidity) && (0...200).contains(value.wind_speed)
              }) else { throw URLError(.cannotParseResponse) }
        let future = records.filter { $0.0 >= current.0 }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        func timestamp(_ value: Date) -> String { formatter.string(from: value) }
        func symbol(_ record: Payload.Record) -> String { record.data.next_1_hours?.summary.symbol_code ?? record.data.next_6_hours?.summary.symbol_code ?? record.data.next_12_hours?.summary.symbol_code ?? "unknown" }
        func daylight(_ item: (Date, Payload.Record)) -> Bool {
            let value = symbol(item.1)
            if value.hasSuffix("_day") { return true }
            if value.hasSuffix("_night") || value.hasSuffix("_polartwilight") { return false }
            return isDaylight(at: item.0, latitude: location.latitude, longitude: location.longitude)
        }
        let details = current.1.data.instant.details
        guard details.air_temperature.isFinite, (0...100).contains(details.relative_humidity), details.wind_speed >= 0 else { throw URLError(.cannotParseResponse) }
        let hourly = Array(future.prefix(48))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let groups = Dictionary(grouping: future, by: { calendar.startOfDay(for: $0.0) })
        let days = Array(groups.keys.sorted().prefix(5))
        let daily = days.compactMap { day -> (Date, Int, Double, Double)? in
            guard let samples = groups[day], let minimum = samples.map({ $0.1.data.instant.details.air_temperature }).min(), let maximum = samples.map({ $0.1.data.instant.details.air_temperature }).max() else { return nil }
            let representative = samples.min { abs(calendar.component(.hour, from: $0.0) - 12) < abs(calendar.component(.hour, from: $1.0) - 12) }!
            return (day, conditionCode(symbol(representative.1)), maximum, minimum)
        }
        let attribution = WeatherProviderAttribution(serviceName: "MET Norway", legalPageURL: URL(string: "https://www.met.no/en")!, licenseURL: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
        return WeatherForecast(
            current: .init(time: timestamp(current.0), temperature_2m: details.air_temperature, apparent_temperature: nil, relative_humidity_2m: details.relative_humidity, is_day: daylight(current) ? 1 : 0, weather_code: conditionCode(symbol(current.1)), wind_speed_10m: details.wind_speed * 3.6, summary: nil),
            hourly: .init(time: hourly.map { timestamp($0.0) }, temperature_2m: hourly.map { $0.1.data.instant.details.air_temperature }, weather_code: hourly.map { conditionCode(symbol($0.1)) }, precipitation_probability: nil, precipitation_amount: hourly.map { $0.1.data.next_1_hours?.details.precipitation_amount ?? $0.1.data.next_6_hours?.details.precipitation_amount }, precipitation_period_hours: hourly.map { $0.1.data.next_1_hours?.details.precipitation_amount != nil ? 1 : 6 }, daylight: hourly.map(daylight), epoch: hourly.map { $0.0.timeIntervalSince1970 }),
            daily: .init(time: daily.map { String(timestamp($0.0).prefix(10)) }, weather_code: daily.map { $0.1 }, temperature_2m_max: daily.map { $0.2 }, temperature_2m_min: daily.map { $0.3 }),
            timezone: zone.identifier, provider: "metNorway", attribution: attribution, updatedAt: updatedAt)
    }

    public static func conditionCode(_ symbol: String) -> Int {
        let stem = symbol.components(separatedBy: "_")[0]
        if stem.contains("thunder") { return 95 }
        if stem.contains("snow") || stem.contains("sleet") { return 73 }
        if stem.contains("rain") { return 61 }
        switch stem {
        case "clearsky", "fair": return 0
        case "partlycloudy": return 2
        case "cloudy": return 3
        case "fog": return 45
        default: return -1
        }
    }

    public static func isDaylight(at date: Date, latitude: Double, longitude: Double) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
        let hour = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
        let angle = 2 * Double.pi / 365 * (day - 1 + (hour - 12) / 24)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(angle) - 0.032077 * sin(angle) - 0.014615 * cos(2 * angle) - 0.040849 * sin(2 * angle))
        let declination = 0.006918 - 0.399912 * cos(angle) + 0.070257 * sin(angle) - 0.006758 * cos(2 * angle) + 0.000907 * sin(2 * angle) - 0.002697 * cos(3 * angle) + 0.00148 * sin(3 * angle)
        let latitudeRadians = latitude * .pi / 180
        let hourAngle = (hour * 60 + equation + 4 * longitude) / 4 - 180
        let elevation = sin(latitudeRadians) * sin(declination) + cos(latitudeRadians) * cos(declination) * cos(hourAngle * .pi / 180)
        return elevation > cos(90.833 * .pi / 180)
    }
}
