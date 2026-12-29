import Foundation

final class MockWeatherProtocol: URLProtocol {
    static let lock = NSLock()
    static var responseStatus = 200
    static var responseHeaders: [String: String] = [:]
    static var requests: [URLRequest] = []
    static let payload = Data("{\"forecast\":true}".utf8)

    static func configure(status: Int, headers: [String: String], reset: Bool = true) {
        lock.lock(); defer { lock.unlock() }
        responseStatus = status
        responseHeaders = headers
        if reset { requests = [] }
    }
    static func recorded() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return requests }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let status = Self.responseStatus
        let headers = Self.responseHeaders
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status == 200 { client?.urlProtocol(self, didLoad: Self.payload) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct WeatherTransportTests {
    static let url = URL(string: "https://example.invalid/forecast")!

    static func main() async throws {
        try await expiresAndPersistence()
        try await conditionalRevalidation()
        try await retryAfterPersists()
        print("Executed 3 isolated weather transport cases.")
    }
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockWeatherProtocol.self]
        return URLSession(configuration: configuration)
    }
    static func folder() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("DynoWeatherTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }
    static func httpDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.string(from: date)
    }
    static func expect(_ condition: Bool, _ message: String) throws { if !condition { throw MediaError.message(message) } }

    static func expiresAndPersistence() async throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        MockWeatherProtocol.configure(status: 200, headers: ["Expires": httpDate(Date().addingTimeInterval(3600)), "Last-Modified": httpDate(Date())])
        let transport = MetNorwayTransport(folder: directory, session: session())
        let first = try await transport.data(for: url)
        let second = try await transport.data(for: url)
        let restarted = MetNorwayTransport(folder: directory, session: session())
        let third = try await restarted.data(for: url)
        try expect(first == second && second == third && MockWeatherProtocol.recorded().count == 1, "MET Expires was not respected across memory/disk cache reuse.")
        try expect(MockWeatherProtocol.recorded()[0].value(forHTTPHeaderField: "User-Agent")?.contains("support@saryam.com") == true, "Missing identifying User-Agent.")
        print("PASS Expires caching survives transport restart and identifies the publisher")
    }

    static func conditionalRevalidation() async throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let modified = httpDate(Date().addingTimeInterval(-600))
        MockWeatherProtocol.configure(status: 200, headers: ["Expires": httpDate(Date().addingTimeInterval(3600)), "Last-Modified": modified])
        let original = MetNorwayTransport(folder: directory, session: session())
        _ = try await original.data(for: url)
        let file = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first!
        var record = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        record["expires"] = Date().addingTimeInterval(-1).timeIntervalSinceReferenceDate
        try JSONSerialization.data(withJSONObject: record).write(to: file)
        MockWeatherProtocol.configure(status: 304, headers: ["Expires": httpDate(Date().addingTimeInterval(3600))], reset: false)
        let restarted = MetNorwayTransport(folder: directory, session: session())
        let result = try await restarted.data(for: url)
        let requests = MockWeatherProtocol.recorded()
        try expect(result == MockWeatherProtocol.payload && requests.count == 2 && requests[1].value(forHTTPHeaderField: "If-Modified-Since") == modified, "Conditional revalidation or 304 payload reuse failed.")
        print("PASS expired forecasts use If-Modified-Since and retain data on HTTP 304")
    }

    static func retryAfterPersists() async throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        MockWeatherProtocol.configure(status: 429, headers: ["Retry-After": "3600"])
        let original = MetNorwayTransport(folder: directory, session: session())
        var rejected = false
        do { _ = try await original.data(for: url) } catch { rejected = true }
        try expect(rejected, "The provider throttle response did not fail the request.")
        let restarted = MetNorwayTransport(folder: directory, session: session())
        rejected = false
        do { _ = try await restarted.data(for: url) } catch { rejected = true }
        try expect(rejected, "The persisted throttle was not enforced.")
        try expect(MockWeatherProtocol.recorded().count == 1, "Restarting bypassed the provider Retry-After pause.")
        print("PASS provider Retry-After pauses survive transport restart")
    }
}
