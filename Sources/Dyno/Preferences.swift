import Foundation
import DynoCore

enum IslandTab: String, Codable, CaseIterable, Identifiable {
    case overview, focus, shelf, notes, settings
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .focus: return "circle.dotted.circle.fill"
        case .shelf: return "tray.fill"
        case .notes: return "note.text"
        case .settings: return "gearshape.fill"
        }
    }
}

struct Preferences: Codable {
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
    var focusSound = FocusSound.off
    var focusSoundVolume: Double = 0.35
    var metronomeBPM = 60
    var showBreakScreen = false
    var logFocusToCalendar = false
    var confirmFocusInterruptions = false
    var eyeBreak = EyeBreakConfiguration()
    var mcpEnabled = false
    var mcpAllowClipboard = false
    var launcher = LauncherPreferences()

    init() {}

    func isHidden(_ tab: IslandTab) -> Bool { hiddenTabs.contains(tab) }
    mutating func setHidden(_ tab: IslandTab, _ hidden: Bool) {
        if hidden { hiddenTabs.insert(tab) } else { hiddenTabs.remove(tab) }
    }

    private enum CodingKeys: String, CodingKey {
        case reduceMotion, sound, screenID, followActiveScreen, hideInFullscreen
        case appearance, accentColor, islandWidth, floating, hiddenTabs, onboardingComplete, bluetooth
        case focusSound, focusSoundVolume, metronome, metronomeBPM, showBreakScreen, logFocusToCalendar, confirmFocusInterruptions
        case eyeBreak, mcpEnabled, mcpAllowClipboard
        case acceptedLegalVersion, legalAcceptedAt, lastRelease, launcher
        case glass, frosting, checkForUpdates, updateCheckedAt, latestVersion, dismissedUpdate
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(reduceMotion, forKey: .reduceMotion)
        try values.encode(sound, forKey: .sound)
        try values.encode(screenID, forKey: .screenID)
        try values.encode(followActiveScreen, forKey: .followActiveScreen)
        try values.encode(hideInFullscreen, forKey: .hideInFullscreen)
        try values.encode(appearance, forKey: .appearance)
        try values.encode(accentColor, forKey: .accentColor)
        try values.encode(glass, forKey: .glass)
        try values.encode(frosting, forKey: .frosting)
        try values.encode(islandWidth, forKey: .islandWidth)
        try values.encode(floating, forKey: .floating)
        try values.encode(hiddenTabs, forKey: .hiddenTabs)
        try values.encode(onboardingComplete, forKey: .onboardingComplete)
        try values.encodeIfPresent(acceptedLegalVersion, forKey: .acceptedLegalVersion)
        try values.encodeIfPresent(legalAcceptedAt, forKey: .legalAcceptedAt)
        try values.encodeIfPresent(lastRelease, forKey: .lastRelease)
        try values.encode(checkForUpdates, forKey: .checkForUpdates)
        try values.encodeIfPresent(updateCheckedAt, forKey: .updateCheckedAt)
        try values.encodeIfPresent(latestVersion, forKey: .latestVersion)
        try values.encodeIfPresent(dismissedUpdate, forKey: .dismissedUpdate)
        try values.encode(bluetooth, forKey: .bluetooth)
        try values.encode(focusSound, forKey: .focusSound)
        try values.encode(focusSoundVolume, forKey: .focusSoundVolume)
        try values.encode(metronomeBPM, forKey: .metronomeBPM)
        try values.encode(showBreakScreen, forKey: .showBreakScreen)
        try values.encode(logFocusToCalendar, forKey: .logFocusToCalendar)
        try values.encode(confirmFocusInterruptions, forKey: .confirmFocusInterruptions)
        try values.encode(eyeBreak, forKey: .eyeBreak)
        try values.encode(mcpEnabled, forKey: .mcpEnabled)
        try values.encode(mcpAllowClipboard, forKey: .mcpAllowClipboard)
        try values.encode(launcher, forKey: .launcher)
    }

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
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
        // Legacy state files may list removed tabs (e.g. weather, media, timers, clipboard); keep only valid tabs.
        if let rawTabs = try values.decodeIfPresent([String].self, forKey: .hiddenTabs) {
            hiddenTabs = Set(rawTabs.compactMap(IslandTab.init(rawValue:)))
        }
        onboardingComplete = try values.decodeIfPresent(Bool.self, forKey: .onboardingComplete) ?? onboardingComplete
        acceptedLegalVersion = try? values.decode(String.self, forKey: .acceptedLegalVersion)
        legalAcceptedAt = try? values.decode(Date.self, forKey: .legalAcceptedAt)
        lastRelease = try? values.decode(String.self, forKey: .lastRelease)
        checkForUpdates = try values.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? checkForUpdates
        updateCheckedAt = try? values.decode(Date.self, forKey: .updateCheckedAt)
        latestVersion = try? values.decode(String.self, forKey: .latestVersion)
        dismissedUpdate = try? values.decode(String.self, forKey: .dismissedUpdate)
        bluetooth = try values.decodeIfPresent(Bool.self, forKey: .bluetooth) ?? bluetooth
        if let decodedSound = try? values.decodeIfPresent(FocusSound.self, forKey: .focusSound) {
            focusSound = decodedSound
        } else if (try? values.decodeIfPresent(Bool.self, forKey: .metronome)) == true {
            focusSound = .metronome
        }
        focusSoundVolume = min(1, max(0.05, try values.decodeIfPresent(Double.self, forKey: .focusSoundVolume) ?? focusSoundVolume))
        metronomeBPM = min(120, max(40, try values.decodeIfPresent(Int.self, forKey: .metronomeBPM) ?? metronomeBPM))
        showBreakScreen = try values.decodeIfPresent(Bool.self, forKey: .showBreakScreen) ?? showBreakScreen
        logFocusToCalendar = try values.decodeIfPresent(Bool.self, forKey: .logFocusToCalendar) ?? logFocusToCalendar
        confirmFocusInterruptions = try values.decodeIfPresent(Bool.self, forKey: .confirmFocusInterruptions) ?? confirmFocusInterruptions
        eyeBreak = (try? values.decodeIfPresent(EyeBreakConfiguration.self, forKey: .eyeBreak)) ?? eyeBreak
        mcpEnabled = try values.decodeIfPresent(Bool.self, forKey: .mcpEnabled) ?? mcpEnabled
        mcpAllowClipboard = try values.decodeIfPresent(Bool.self, forKey: .mcpAllowClipboard) ?? mcpAllowClipboard
        launcher = (try? values.decodeIfPresent(LauncherPreferences.self, forKey: .launcher)) ?? launcher
    }
}
