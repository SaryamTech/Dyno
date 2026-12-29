import Foundation

/// Finds the video-call link in an event's address, place or notes.
public enum MeetingLink {
    private static let services = [
        "zoom.us": "Zoom", "meet.google.com": "Google Meet", "teams.microsoft.com": "Teams", "teams.live.com": "Teams", "webex.com": "Webex", "whereby.com": "Whereby",
        "meet.jit.si": "Jitsi", "facetime.apple.com": "FaceTime", "gotomeeting.com": "GoTo", "goto.com": "GoTo", "chime.aws": "Chime", "app.slack.com": "Slack", "discord.gg": "Discord", "around.co": "Around"
    ]
    private static func service(_ url: URL) -> String? {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return nil }
        return services.first { host == $0.key || host.hasSuffix("." + $0.key) }?.value
    }
    public static func find(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) { if let url = match.url, service(url) != nil { return url } }
        }
        return nil
    }
    public static func name(of url: URL) -> String { service(url) ?? "Meeting" }
}
