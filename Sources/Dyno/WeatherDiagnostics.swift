import Darwin
import DynoCore
import Foundation

#if !DYNO_RELEASE
/// Behind scripts/weather-smoke.sh, in development builds only.
@MainActor enum WeatherDiagnostics {
    static func run() async -> Never {
        do {
            let locations = try await WeatherService.search("London")
            guard let location = locations.first else { throw MediaError.message("Apple Maps returned no test search result.") }
            let forecast = try await WeatherService.forecast(for: location, cachedTimeZone: nil)
            print("PASS Apple place search and MET Norway: \(forecast.hourly.time.count) hourly, \(forecast.daily.time.count) daily records; attribution present: \(forecast.attribution != nil)")
            exit(0)
        } catch {
            fputs("Weather smoke test failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
#endif
