import CoreLocation
import CryptoKit
import DynoCore
import Foundation
import MapKit

@MainActor enum WeatherService {
    private static let transport = MetNorwayTransport()

    static func search(_ query: String) async throws -> [WeatherLocation] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .address
        let response = try await MKLocalSearch(request: request).start()
        var identifiers: Set<Int> = []
        return response.mapItems.compactMap { item in
            let placemark = item.placemark
            let coordinate = placemark.coordinate
            guard let id = WeatherLocation.stableIdentifier(latitude: coordinate.latitude, longitude: coordinate.longitude), identifiers.insert(id).inserted else { return nil }
            return WeatherLocation(id: id, name: item.name ?? placemark.locality ?? query, latitude: coordinate.latitude, longitude: coordinate.longitude, country: placemark.country, admin1: placemark.administrativeArea, timeZoneIdentifier: placemark.timeZone?.identifier)
        }
    }

    static func forecast(for location: WeatherLocation, cachedTimeZone: String?) async throws -> WeatherForecast {
        guard WeatherLocation.stableIdentifier(latitude: location.latitude, longitude: location.longitude) != nil else { throw URLError(.badURL) }
        let zone: String
        if let identifier = location.timeZoneIdentifier ?? cachedTimeZone, TimeZone(identifier: identifier) != nil { zone = identifier }
        else {
            let places = try await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: location.latitude, longitude: location.longitude))
            guard let identifier = places.first?.timeZone?.identifier else { throw MediaError.message("Apple could not resolve this place’s time zone. Search for the city again.") }
            zone = identifier
        }
        var url = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/compact")!
        func coordinate(_ value: Double) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), (value * 10_000).rounded(.towardZero) / 10_000) }
        url.queryItems = [.init(name: "lat", value: coordinate(location.latitude)), .init(name: "lon", value: coordinate(location.longitude))]
        let data = try await transport.data(for: url.url!)
        return try MetNorwayForecast.decode(data, location: location, timeZoneIdentifier: zone)
    }
}

actor MetNorwayTransport {
    private struct Cached: Codable, Sendable { var data: Data; var expires: Date; var lastModified: String? }
    private var cache: [URL: Cached] = [:]
    private var pending: [URL: Task<Cached, Error>] = [:]
    private var blockedUntil = Date.distantPast
    private let folder: URL
    private let session: URLSession

    init(folder: URL? = nil, session: URLSession? = nil) {
        self.folder = folder ?? DynoFolders.support.appendingPathComponent("WeatherHTTP", isDirectory: true)
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.httpShouldSetCookies = false
            self.session = URLSession(configuration: configuration)
        }
        if let data = try? Data(contentsOf: self.folder.appendingPathComponent("backoff.json")), let date = try? JSONDecoder().decode(Date.self, from: data) { blockedUntil = date }
    }

    func data(for url: URL) async throws -> Data {
        let now = Date()
        let file = folder.appendingPathComponent(SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined() + ".json")
        if cache[url] == nil, let data = try? Data(contentsOf: file), data.count <= 3_000_000 { cache[url] = try? JSONDecoder().decode(Cached.self, from: data) }
        if let cached = cache[url], cached.expires > now { return cached.data }
        guard now >= blockedUntil else { throw MediaError.message("MET Norway requested a pause before another weather request. Your last forecast remains available.") }
        if let request = pending[url] { return try await request.value.data }
        let previous = cache[url]
        let request = Task { try await download(url, previous: previous) }
        pending[url] = request
        defer { pending[url] = nil }
        let result = try await request.value
        if cache.count >= 32, let oldest = cache.min(by: { $0.value.expires < $1.value.expires })?.key { cache[oldest] = nil }
        cache[url] = result
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(result).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { }
        return result.data
    }

    private func download(_ url: URL, previous: Cached?) async throws -> Cached {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        request.setValue("Dyno/\(version) (Saryam Engineering Private Limited; support@saryam.com)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        if let modified = previous?.lastModified { request.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let now = Date()
        if response.statusCode == 429 || response.statusCode == 503 {
            blockedUntil = WeatherHTTPPolicy.retryDate(response.value(forHTTPHeaderField: "Retry-After"), now: now)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let encoded = try? JSONEncoder().encode(blockedUntil) { try? encoded.write(to: folder.appendingPathComponent("backoff.json"), options: .atomic) }
            throw MediaError.message("MET Norway is temporarily rate-limited or unavailable. Dyno will wait before retrying.")
        }
        let expiration = WeatherHTTPPolicy.expiration(response.value(forHTTPHeaderField: "Expires"), now: now)
        if response.statusCode == 304, let previous { return Cached(data: previous.data, expires: expiration, lastModified: response.value(forHTTPHeaderField: "Last-Modified") ?? previous.lastModified) }
        guard response.statusCode == 200 || response.statusCode == 203 else { throw MediaError.message("MET Norway could not provide a forecast (HTTP \(response.statusCode)). Please try again later.") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return Cached(data: data, expires: expiration, lastModified: response.value(forHTTPHeaderField: "Last-Modified"))
    }
}
