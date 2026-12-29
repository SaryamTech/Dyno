import Foundation

public enum WeatherHTTPPolicy {
    public static func date(_ header: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header)
    }

    public static func expiration(_ header: String?, now: Date) -> Date {
        max(header.flatMap(date) ?? now.addingTimeInterval(900), now.addingTimeInterval(60))
    }

    public static func retryDate(_ header: String?, now: Date) -> Date {
        if let header, let seconds = Double(header), seconds.isFinite { return now.addingTimeInterval(max(60, seconds)) }
        return max(header.flatMap(date) ?? now.addingTimeInterval(900), now.addingTimeInterval(60))
    }
}
