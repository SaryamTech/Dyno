import Foundation

/// Times, wind and rain of a forecast in the words and units of the user's region.
public struct WeatherText: Sendable {
    private let locale: Locale
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }

    /// The hour of a local time such as “2026-10-31T13:00”.
    public func hour(_ time: String) -> String {
        guard let date = Self.date(time) else { return String(time.suffix(5)) }
        let style = Self.style(locale)
        return [.oneToTwelve, .zeroToEleven].contains(locale.hourCycle) ? date.formatted(style.hour()) : date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
    /// The weekday of a date such as “2026-10-31”.
    public func weekday(_ day: String) -> String {
        guard let date = Self.date(day + "T12:00") else { return String(day.suffix(5)) }
        return date.formatted(Self.style(locale).weekday(.abbreviated))
    }
    public func wind(kilometresPerHour speed: Double) -> String {
        Measurement(value: speed, unit: UnitSpeed.kilometersPerHour).formatted(.measurement(width: .abbreviated, usage: .wind, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }
    public func rain(millimetres amount: Double) -> String {
        Measurement(value: amount, unit: UnitLength.millimeters).formatted(.measurement(width: .abbreviated, usage: .rainfall, numberFormatStyle: .number.precision(.significantDigits(1...2))).locale(locale))
    }

    /// The forecast gives the local time of the place. It is read and written in one fixed zone, so that nothing shifts it.
    private static func date(_ time: String) -> Date? { try? Date(time + ":00Z", strategy: .iso8601) }
    private static func style(_ locale: Locale) -> Date.FormatStyle { Date.FormatStyle(locale: locale, timeZone: .gmt) }
}
