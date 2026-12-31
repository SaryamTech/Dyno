import AppKit
import DynoCore
import SwiftUI

struct PreferencesView: View {
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.launcher) private var launcher
    @State private var showGaps = false
    @State private var clearHistory = false
    @State private var legalDocument: LegalDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Dyno \(LegalDocuments.appVersion)").font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
                Spacer()
                Button("Quit Dyno") { NSApp.terminate(nil) }.buttonStyle(DynoButtonStyle())
            }
            DynoCard("Look & feel") {
                SettingRow("Appearance") {
                    DynoSegments(title: "Appearance", choices: IslandAppearance.allCases.map { ($0.title, $0) }, selection: $store.state.preferences.appearance).frame(width: 240)
                        .onChange(of: store.state.preferences.appearance) { _, _ in store.changed() }
                }
                Text("Neutral surfaces with your choice of accent. System follows your Mac’s Light or Dark appearance.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                GlassSettings()
                accentSettings
                preferenceToggle("Reduce motion", \.reduceMotion)
                preferenceToggle("Completion sounds", \.sound)
                SettingRow("Compact width") {
                    DynoSlider(title: "Compact width", value: $store.state.preferences.islandWidth, range: 200...360, step: 10, spoken: "\(Int(store.state.preferences.islandWidth)) points")
                        .frame(width: 190).onChange(of: store.state.preferences.islandWidth) { _, _ in store.changed() }
                    Text("\(Int(store.state.preferences.islandWidth)) pt").foregroundStyle(DynoPalette.secondary).monospacedDigit().fixedSize()
                }
                Text("The physical notch sets the minimum width. macOS Reduce Motion is also respected.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
            }
            if let launcher {
                DynoCard("Launcher") {
                    HStack {
                        Text("Search apps, files, clipboard, snippets and commands").font(.system(size: 13))
                        Spacer(minLength: 12)
                        ForEach(store.state.preferences.launcher.shortcutEnabled ? store.state.preferences.launcher.shortcut.symbols : [], id: \.self) { KeyCap($0) }
                    }.accessibilityElement(children: .combine)
                    HStack {
                        Button("Open launcher") { launcher.controller.show() }
                        Button("Launcher settings…") { launcher.openSettings() }
                    }.buttonStyle(DynoButtonStyle())
                }
            }
            DynoCard("Local MCP server") {
                SettingSwitch("Enable Local MCP Server for AI tools", isOn: $store.state.preferences.mcpEnabled)
                    .onChange(of: store.state.preferences.mcpEnabled) { _, _ in store.changed() }
                if store.state.preferences.mcpEnabled {
                    SettingSwitch("Allow MCP tools to read clipboard history", isOn: $store.state.preferences.mcpAllowClipboard)
                        .onChange(of: store.state.preferences.mcpAllowClipboard) { _, _ in store.changed() }
                    HStack(spacing: 8) {
                        Circle().fill(store.mcpRunning ? Color.green : Color.orange).frame(width: 7, height: 7)
                        Text(store.mcpRunning ? "Listening locally · 14 tools ready" : (store.mcpError ?? "Starting local socket…"))
                            .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                    }
                    HStack(spacing: 8) {
                        Button("Copy Claude Code") { copyText(MCPSetupGuide.claudeCodeCommand(), label: "Claude Code command") }
                        Button("Copy Codex") { copyText(MCPSetupGuide.codexCommand(), label: "Codex command") }
                        Button("Copy JSON") { copyText(MCPSetupGuide.jsonSnippet(), label: "MCP JSON config") }
                    }.buttonStyle(DynoButtonStyle())
                }
                Text("Lets local AI tools (Claude Code, Codex, Antigravity, Cursor) use Dyno’s focus timer, notes, tasks, shelf, Spotlight search, Vision OCR, and PDF/image tools over a private local socket on this Mac. No network ports are opened.")
                    .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
            }
            DynoCard("About & legal") {
                HStack(spacing: 12) {
                    DynoLogoView(animated: false).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dyno by Saryam").fontWeight(.semibold)
                        Text("Tamil Nadu, India · \(LegalDocuments.appVersion)").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                        Text(LegalDocuments.configuration.publisherName).font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
                        Text(LegalDocuments.configuration.publicRelease ? (LegalDocuments.configuration.releaseQAApproved ? "Free direct-download release" : "Release candidate — for testing only") : "Development preview — not a public release").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
                    }
                }
                HStack {
                    Button("Terms & EULA") { legalDocument = .terms }
                    Button("Privacy") { legalDocument = .privacy }
                    Button("Third-party notices") { legalDocument = .notices }
                    Spacer()
                    Button("Show the welcome") { NotificationCenter.default.post(name: .dynoShowWelcome, object: nil) }
                }.buttonStyle(DynoLinkStyle())
                Text("\(LegalDocuments.configuration.publisherAddress)\nGSTIN: \(LegalDocuments.configuration.gstNumber)")
                    .font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).textSelection(.enabled)
                Link("Support & privacy: support@saryam.com", destination: URL(string: "mailto:support@saryam.com?subject=Dyno%20Support")!).buttonStyle(DynoLinkStyle())
                    .font(.system(size: 12))
            }
            DynoCard("Updates") { UpdateSettings() }
            DynoCard("Where Dyno lives") {
                SettingRow("Display") {
                    DynoChoice(title: "Display", choices: [("Automatic, notched first", 0)] + NSScreen.screens.map { ($0.localizedName, $0.displayID) }, selection: $store.state.preferences.screenID)
                        .onChange(of: store.state.preferences.screenID) { _, _ in store.changed() }
                }
                preferenceToggle("Follow pointer display when switching apps", \.followActiveScreen)
                preferenceToggle("Floating island, even on notched displays", \.floating)
                preferenceToggle("Hide over fullscreen windows", \.hideInFullscreen)
                preferenceToggle("Read connected Bluetooth devices", \.bluetooth)
                SettingSwitch("Launch at login", isOn: Binding(get: { store.loginEnabled }, set: { store.setLogin($0) }))
                if let error = store.loginError { Text(error).font(.system(size: 12)).foregroundStyle(DynoPalette.ink) }
                Text("Control–Option–Space toggles Dyno. Control–Option–D always shows it on the active display, including over fullscreen apps, without leaving the current Space. Right-click the menu-bar icon for every section.")
                    .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
            }
            DynoCard("Your essentials") {
                // Not a lazy grid: Tab would pass over the switches while they are below the edge.
                let tabs = IslandTab.allCases.filter { $0 != .settings }
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 10) {
                    ForEach(Array(stride(from: 0, to: tabs.count, by: 2)), id: \.self) { row in
                        GridRow { ForEach(tabs[row..<min(row + 2, tabs.count)]) { essential($0) } }
                    }
                }
            }
            DynoCard("Focus rituals") {
                SettingRow("Focus sound") {
                    DynoChoice(title: "Focus sound", choices: FocusSound.allCases.map { ($0.title, $0) }, selection: $store.state.preferences.focusSound)
                        .onChange(of: store.state.preferences.focusSound) { _, _ in store.changed() }
                }
                if store.state.preferences.focusSound == .metronome {
                    SettingRow("Metronome speed") {
                        DynoStepper(title: "Metronome speed", value: $store.state.preferences.metronomeBPM, range: 40...120, step: 5, text: "\(store.state.preferences.metronomeBPM) a minute")
                            .onChange(of: store.state.preferences.metronomeBPM) { _, _ in store.changed() }
                    }
                }
                preferenceToggle("Show a dismissible fullscreen break", \.showBreakScreen)
                preferenceToggle("Confirm interruptions in the Focus tab", \.confirmFocusInterruptions)
                SettingSwitch("Log completed focus sessions to Calendar", isOn: Binding(get: { store.state.preferences.logFocusToCalendar }, set: { enabled in
                    if !enabled { store.state.preferences.logFocusToCalendar = false; store.changed(); return }
                    Task {
                        await calendar.requestEvents()
                        store.state.preferences.logFocusToCalendar = calendar.eventsAllowed
                        store.changed()
                        if !calendar.eventsAllowed { store.showToast("Calendar permission is required. No sessions will be exported.") }
                    }
                }))
                Text("Calendar logging creates an event in your writable default calendar for each newly completed work session. Existing history is not uploaded. Interruption confirmation is a gentle guard, not an enforced app/site blocker.")
                    .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
            }
            DynoCard("Permissions & data") {
                HStack {
                    Text("Timer notifications · \(store.notificationStatus)")
                    Spacer()
                    Button("Enable") { Task { await store.requestNotifications() } }.buttonStyle(DynoButtonStyle())
                }
                Text("No analytics. Notes, session history, clipboard history, and shelf copies stay in Application Support/Dyno. Currency conversions load a daily public rate list from the European Central Bank. The daily check for a new version goes to GitHub. AI questions go only to the service you set up. Media metadata, OCR, PDF/image tools, and the optional Local MCP Server stay strictly on this Mac.")
                    .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                HStack {
                    Button("Open data folder") { NSWorkspace.shared.open(store.supportURL) }
                    Button("Export focus history…") { store.exportHistory() }
                    Button("Clear history…") { clearHistory = true }
                }.buttonStyle(DynoButtonStyle())
                Link("macOS privacy settings", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security")!).buttonStyle(DynoLinkStyle())
            }
            DynoCard("Build status") {
                Button(showGaps ? "Hide integration limitations" : "Show integration limitations") { showGaps.toggle() }.buttonStyle(DynoPlainButtonStyle())
                if showGaps {
                    Text("System notification mirroring, native HUD replacement, brightness control, AirPods battery and switching, lock-screen widgets, and hard app or site blocking are not implemented. Local MCP uses an owner-only Unix socket on this Mac and never opens a network port.")
                        .font(.system(size: 13)).foregroundStyle(DynoPalette.secondary).textSelection(.enabled)
                }
            }
        }
        .font(.system(size: 13))
        .onAppear { store.refreshLoginStatus() }
        .sheet(item: $legalDocument) { LegalDocumentView(document: $0) }
        .confirmationDialog("Delete all completed focus session history?", isPresented: $clearHistory) {
            Button("Delete history", role: .destructive) { store.clearFocusHistory() }
        }
    }

    private func copyText(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.showToast("Copied \(label).")
    }

    private func essential(_ tab: IslandTab) -> some View {
        SettingSwitch(tab.title, isOn: Binding(get: { !store.state.preferences.isHidden(tab) }, set: { enabled in
            store.state.preferences.setHidden(tab, !enabled)
            if store.state.preferences.isHidden(store.tab) { store.tab = .settings }
            store.changed()
        }))
    }
    private func preferenceToggle(_ title: String, _ keyPath: WritableKeyPath<Preferences, Bool>) -> some View {
        SettingSwitch(title, isOn: Binding(get: { store.state.preferences[keyPath: keyPath] }, set: {
            store.state.preferences[keyPath: keyPath] = $0
            store.changed(reschedule: keyPath == \.sound)
        }))
    }

    private var accentSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Accent colour")
                Spacer()
                if store.state.preferences.accentColor != .hotRed {
                    Button("Reset to red") { setAccent(.hotRed) }.buttonStyle(DynoPlainButtonStyle()).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                }
            }
            HStack(spacing: 6) {
                ForEach(AccentPreset.allCases) { preset in
                    Button { setAccent(preset.color) } label: {
                        Circle().fill(preset.color.swiftUIColor)
                            .overlay {
                                if store.state.preferences.accentColor == preset.color {
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(preset.color.foreground.swiftUIColor)
                                }
                            }
                            .frame(width: 22, height: 22)
                            .frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(DynoPlainButtonStyle(radius: 14, outset: -2)).help(preset.rawValue)
                    .accessibilityLabel(preset.rawValue)
                    .accessibilityAddTraits(store.state.preferences.accentColor == preset.color ? [.isSelected] : [])
                }
                Spacer(minLength: 4)
                Text(store.state.preferences.accentColor.hexString).font(.system(size: 12)).monospacedDigit().foregroundStyle(DynoPalette.secondary).accessibilityHidden(true)
                DynoColorButton(title: "Custom accent colour", color: Binding(get: { store.state.preferences.accentColor }, set: setAccent))
            }
            Text("Applies across all tabs and saves automatically. Adjusted for legibility in Light and Dark.")
                .font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setAccent(_ color: AccentColor) {
        guard store.state.preferences.accentColor != color else { return }
        store.state.preferences.accentColor = color
        store.changed()
    }
}
