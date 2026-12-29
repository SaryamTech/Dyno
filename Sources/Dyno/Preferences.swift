import Foundation
import DynoCore

enum IslandTab: String, Codable, CaseIterable, Identifiable {
    case overview, focus, timers, weather, media, clipboard, shelf, notes, settings
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .focus: return "circle.dotted.circle.fill"
        case .timers: return "timer"
        case .weather: return "cloud.sun.fill"
        case .media: return "play.rectangle.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .shelf: return "tray.fill"
        case .notes: return "note.text"
        case .settings: return "gearshape.fill"
        }
    }
}

struct Preferences: Codable {
    var fahrenheit = false
    var animateWeather = true
    var reduceMotion = false
    var sound = true
    var screenID: UInt32 = 0
    var followActiveScreen = false
    var hideInFullscreen = true
    var appearance = IslandAppearance.system
    var accentColor = AccentColor.hotRed
    /// Glass or solid, for the open island and the launcher, and how frosted the glass is.
    var glass = true
    var frosting = 0.25
    var islandWidth: Double = 220
    var floating = false
    var hiddenTabs: Set<IslandTab> = []
    var onboardingComplete = false
    var acceptedLegalVersion: String?
    var legalAcceptedAt: Date?
    /// The release whose welcome was shown last. Another one means Dyno was updated.
    var lastRelease: String?
    var checkForUpdates = true
    var updateCheckedAt: Date?
    /// The newest version on GitHub, and the one whose notice was closed.
    var latestVersion: String?
    var dismissedUpdate: String?
    var bluetooth = false
    var metronome = false
    var metronomeBPM = 60
    var showBreakScreen = false
    var logFocusToCalendar = false
    var confirmFocusInterruptions = false
    var launcher = LauncherPreferences()

    init() {}
    /// Dyno 1.0 rejects a file with a tab name it does not know, so the newer Clipboard tab is stored elsewhere.
    func isHidden(_ tab: IslandTab) -> Bool { tab == .clipboard ? launcher.hideClipboardTab : hiddenTabs.contains(tab) }
    mutating func setHidden(_ tab: IslandTab, _ hidden: Bool) {
        if tab == .clipboard { launcher.hideClipboardTab = hidden } else if hidden { hiddenTabs.insert(tab) } else { hiddenTabs.remove(tab) }
    }
    private enum CodingKeys: String, CodingKey {
        case fahrenheit, animateWeather, reduceMotion, sound, screenID, followActiveScreen, hideInFullscreen
        case appearance, accentColor, islandWidth, floating, hiddenTabs, onboardingComplete, bluetooth
        case metronome, metronomeBPM, showBreakScreen, logFocusToCalendar, confirmFocusInterruptions
        case acceptedLegalVersion, legalAcceptedAt, lastRelease, launcher
        case glass, frosting, checkForUpdates, updateCheckedAt, latestVersion, dismissedUpdate
    }
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        fahrenheit = try values.decodeIfPresent(Bool.self, forKey: .fahrenheit) ?? fahrenheit
        animateWeather = try values.decodeIfPresent(Bool.self, forKey: .animateWeather) ?? animateWeather
        reduceMotion = try values.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? reduceMotion
        sound = try values.decodeIfPresent(Bool.self, forKey: .sound) ?? sound
        screenID = try values.decodeIfPresent(UInt32.self, forKey: .screenID) ?? screenID
        followActiveScreen = try values.decodeIfPresent(Bool.self, forKey: .followActiveScreen) ?? followActiveScreen
        hideInFullscreen = try values.decodeIfPresent(Bool.self, forKey: .hideInFullscreen) ?? hideInFullscreen
        appearance = try values.decodeIfPresent(IslandAppearance.self, forKey: .appearance) ?? appearance
        accentColor = (try? values.decode(AccentColor.self, forKey: .accentColor)) ?? accentColor
        glass = try values.decodeIfPresent(Bool.self, forKey: .glass) ?? glass
        frosting = min(1, max(0, try values.decodeIfPresent(Double.self, forKey: .frosting) ?? frosting))
        islandWidth = min(360, max(200, try values.decodeIfPresent(Double.self, forKey: .islandWidth) ?? islandWidth))
        floating = try values.decodeIfPresent(Bool.self, forKey: .floating) ?? floating
        hiddenTabs = try values.decodeIfPresent(Set<IslandTab>.self, forKey: .hiddenTabs) ?? hiddenTabs
        onboardingComplete = try values.decodeIfPresent(Bool.self, forKey: .onboardingComplete) ?? onboardingComplete
        acceptedLegalVersion = try? values.decode(String.self, forKey: .acceptedLegalVersion)
        legalAcceptedAt = try? values.decode(Date.self, forKey: .legalAcceptedAt)
        lastRelease = try? values.decode(String.self, forKey: .lastRelease)
        checkForUpdates = try values.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? checkForUpdates
        updateCheckedAt = try? values.decode(Date.self, forKey: .updateCheckedAt)
        latestVersion = try? values.decode(String.self, forKey: .latestVersion)
        dismissedUpdate = try? values.decode(String.self, forKey: .dismissedUpdate)
        bluetooth = try values.decodeIfPresent(Bool.self, forKey: .bluetooth) ?? bluetooth
        metronome = try values.decodeIfPresent(Bool.self, forKey: .metronome) ?? metronome
        metronomeBPM = min(120, max(40, try values.decodeIfPresent(Int.self, forKey: .metronomeBPM) ?? metronomeBPM))
        showBreakScreen = try values.decodeIfPresent(Bool.self, forKey: .showBreakScreen) ?? showBreakScreen
        logFocusToCalendar = try values.decodeIfPresent(Bool.self, forKey: .logFocusToCalendar) ?? logFocusToCalendar
        confirmFocusInterruptions = try values.decodeIfPresent(Bool.self, forKey: .confirmFocusInterruptions) ?? confirmFocusInterruptions
        launcher = (try? values.decodeIfPresent(LauncherPreferences.self, forKey: .launcher)) ?? launcher
    }
}
