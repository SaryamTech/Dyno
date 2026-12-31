import Foundation

/// A task title paired with an optional due date parsed from plain English.
public struct ParsedTask: Equatable, Sendable {
    public var title: String
    public var dueAt: Date?

    public init(title: String, dueAt: Date? = nil) {
        self.title = title
        self.dueAt = dueAt
    }
}

/// Parses quick plain-English task lines like "Call Mom tomorrow 5pm" or "Stretch in 30 min".
public enum NaturalTask {
    private static let weekdays: [(names: [String], weekday: Int)] = [
        (["sunday", "sun"], 1),
        (["monday", "mon"], 2),
        (["tuesday", "tue", "tues"], 3),
        (["wednesday", "wed"], 4),
        (["thursday", "thu", "thur", "thurs"], 5),
        (["friday", "fri"], 6),
        (["saturday", "sat"], 7),
    ]

    public static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedTask {
        let original = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return ParsedTask(title: "", dueAt: nil) }

        var working = original

        // 1. Relative offset: "in 20 min", "in 2 hours", "in 3 days"
        if let match = working.firstMatch(of: #/(?i)\bin\s+(\d{1,3})\s*(m|min|mins|minute|minutes|h|hr|hrs|hour|hours|d|day|days)\b/#),
           let amount = Int(match.1), amount > 0 {
            let unit = match.2.lowercased()
            let seconds: TimeInterval
            if unit.hasPrefix("d") { seconds = TimeInterval(amount) * 86400 }
            else if unit.hasPrefix("h") { seconds = TimeInterval(amount) * 3600 }
            else { seconds = TimeInterval(amount) * 60 }
            working.removeSubrange(match.range)
            let cleaned = cleanTitle(working, fallback: original)
            return ParsedTask(title: cleaned, dueAt: now.addingTimeInterval(seconds))
        }

        // 2. Day reference: today, tonight, tomorrow, weekday
        var targetDay: Date?
        var defaultHour = 9
        var matchedDate = false

        if let match = working.firstMatch(of: #/(?i)\b(?:on\s+)?(tonight|today|tomorrow|tmrw)\b/#) {
            let word = match.1.lowercased()
            if word == "tonight" {
                targetDay = calendar.startOfDay(for: now)
                defaultHour = 20
            } else if word == "today" {
                targetDay = calendar.startOfDay(for: now)
                defaultHour = max(9, min(21, calendar.component(.hour, from: now) + 1))
            } else {
                targetDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
                defaultHour = 9
            }
            working.removeSubrange(match.range)
            matchedDate = true
        } else if let weekdayMatch = matchWeekday(in: working) {
            let currentWeekday = calendar.component(.weekday, from: now)
            var delta = weekdayMatch.weekday - currentWeekday
            if delta <= 0 || weekdayMatch.forcedNext { delta += 7 }
            targetDay = calendar.date(byAdding: .day, value: delta, to: calendar.startOfDay(for: now))
            defaultHour = 9
            working.removeSubrange(weekdayMatch.range)
            matchedDate = true
        }

        // 3. Explicit time: "at 5pm", "5:30 pm", "at 14:30", "at noon", "at midnight"
        var explicitHour: Int?
        var explicitMinute = 0

        if let match = working.firstMatch(of: #/(?i)\b(?:at\s+)?(noon|midnight)\b/#) {
            explicitHour = match.1.lowercased() == "noon" ? 12 : 0
            explicitMinute = 0
            working.removeSubrange(match.range)
        } else if let match = working.firstMatch(of: #/(?i)\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b/#),
                  let rawHour = Int(match.1), (1...12).contains(rawHour) {
            let minute = match.2.flatMap { Int($0) } ?? 0
            if (0...59).contains(minute) {
                let isPM = match.3.lowercased() == "pm"
                explicitHour = rawHour == 12 ? (isPM ? 12 : 0) : (isPM ? rawHour + 12 : rawHour)
                explicitMinute = minute
                working.removeSubrange(match.range)
            }
        } else if let match = working.firstMatch(of: #/(?i)\b(?:at\s+)?([01]?\d|2[0-3]):([0-5]\d)\b/#),
                  let hour = Int(match.1), let minute = Int(match.2) {
            explicitHour = hour
            explicitMinute = minute
            working.removeSubrange(match.range)
        }

        guard matchedDate || explicitHour != nil else {
            return ParsedTask(title: original, dueAt: nil)
        }

        let baseDay = targetDay ?? calendar.startOfDay(for: now)
        let hour = explicitHour ?? defaultHour
        let minute = explicitHour != nil ? explicitMinute : 0
        var components = calendar.dateComponents([.year, .month, .day], from: baseDay)
        components.hour = hour
        components.minute = minute
        components.second = 0

        var due = calendar.date(from: components)
        // If only a time was given (e.g. "at 8am") and that time already passed today, schedule for tomorrow.
        if !matchedDate, let candidate = due, candidate <= now {
            due = calendar.date(byAdding: .day, value: 1, to: candidate)
        }

        return ParsedTask(title: cleanTitle(working, fallback: original), dueAt: due)
    }

    private struct WeekdayMatch {
        var weekday: Int
        var forcedNext: Bool
        var range: Range<String.Index>
    }

    private static func matchWeekday(in text: String) -> WeekdayMatch? {
        for entry in weekdays {
            for name in entry.names {
                let pattern = "(?i)\\b(?:(next|on)\\s+)?\(name)\\b"
                if let regex = try? Regex(pattern), let match = text.firstMatch(of: regex) {
                    let prefix = text[match.range].lowercased()
                    let forcedNext = prefix.hasPrefix("next ")
                    return WeekdayMatch(weekday: entry.weekday, forcedNext: forcedNext, range: match.range)
                }
            }
        }
        return nil
    }

    private static func cleanTitle(_ text: String, fallback: String) -> String {
        var cleaned = text.replacing(#/\s+/#, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip dangling prepositions left behind after removing a trailing time phrase.
        cleaned = cleaned.replacing(#/(?i)\s+\b(at|on|by|for)\b\s*$/#, with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",-")))
        return cleaned.isEmpty ? fallback : cleaned
    }
}
