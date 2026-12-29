import Foundation

/// What the splash says after an update. The release check wants it written for the version it ships with.
public struct WhatsNew: Codable, Equatable, Sendable {
    public var version: String
    public var lines: [String]
    public init(version: String, lines: [String]) { self.version = version; self.lines = lines }
}

public struct ReleaseMetadata: Codable, Equatable, Sendable {
    public var publisherName = "Saryam Engineering Private Limited"
    public var publisherCountry = "India"
    public var publisherState = "Tamil Nadu"
    public var publisherAddress = "Industrial Plot No. 11, Area III, Nagavalli Amman Koil Street, Maraimalai Nagar, Chengalpattu, Tamil Nadu 603209, India"
    public var gstNumber = "33AAPCS9068L1ZJ"
    public var supportEmail = "support@saryam.com"
    public var bundleIdentifier = "com.Saryam.Dyno"
    public var teamID = ""
    public var version = "1.1.0"
    public var buildNumber = "1"
    public var legalVersion = "2026-12-30"
    /// The public repository on GitHub, as owner/name. Its releases are what people download.
    public var updateRepository = "SaryamTech/Dyno"
    public var publicRelease = false
    public var legalReviewApproved = false
    public var weatherUseApproved = false
    public var weatherProvider = "metNorway"
    public var releaseQAApproved = false
    public var whatsNew = WhatsNew(version: "1.1.0", lines: ["A launcher on ⌘Space.", "A dashboard, clipboard and snippets.", "A new glass look."])

    public init() {}

    public func requiresAcceptance(savedVersion: String?) -> Bool {
        publicRelease && (!legalReviewApproved || savedVersion != legalVersion)
    }
    /// Every build that goes out is a release of its own.
    public var release: String { "\(version) (\(buildNumber))" }
    /// “1.2” for 1.2.0, and 1.2.1 as it is.
    public var shortVersion: String { version.hasSuffix(".0") ? String(version.dropLast(2)) : version }
    public func isUpdate(lastRelease: String?) -> Bool { publicRelease && lastRelease != release }
}
