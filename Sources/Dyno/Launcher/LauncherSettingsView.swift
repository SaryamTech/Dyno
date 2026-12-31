import AppKit
import DynoCore
import SwiftUI

struct LauncherSettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, clipboard, snippets, ai, tools, sync, mcp
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ai: return "AI"
            case .tools: return "Scripts and tools"
            case .mcp: return "Local MCP"
            default: return rawValue.capitalized
            }
        }
        var symbol: String {
            switch self {
            case .general: return "command"; case .clipboard: return "doc.on.clipboard"; case .snippets: return "text.quote"; case .ai: return "sparkles"
            case .tools: return "terminal"; case .sync: return "arrow.triangle.2.circlepath"; case .mcp: return "cpu"
            }
        }
    }
    let services: LauncherServices
    @State var section: Section
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var clipboard: ClipboardHistory
    @Environment(\.dynoAccent) private var accent
    @FocusState private var focus: String?
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [String] = []
    @State private var excluded = ""

    private var preferences: Binding<LauncherPreferences> { Binding(get: { store.state.preferences.launcher }, set: { services.preferences = $0 }) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Section.allCases) { item in
                    Button { section = item } label: {
                        HStack(spacing: 8) { Image(systemName: item.symbol).frame(width: 18); Text(item.title) }.font(.system(size: 13, weight: item == section ? .semibold : .regular)).foregroundStyle(item == section ? accent.color : DynoPalette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 30)
                            .background(item == section ? accent.color.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(DynoPlainButtonStyle(radius: 9, outset: 0)).accessibilityAddTraits(item == section ? [.isSelected] : [])
                }
                Spacer()
            }.padding(12).frame(width: 190)
            Rectangle().fill(DynoPalette.hairline).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }.id(section)
        }
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .general: general
        case .clipboard: clipboardSettings
        case .snippets: snippets
        case .ai: ai
        case .tools: tools
        case .sync: sync
        case .mcp: mcpSettings
        }
    }
    private var separator: some View { Rectangle().fill(DynoPalette.hairline).frame(height: 1) }
    private func note(_ text: String) -> some View { Text(text).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }

    // MARK: Sections

    @ViewBuilder private var general: some View {
        let settings = preferences.wrappedValue, commandSpace = LauncherPreferences.defaultShortcut
        if let spotlight = services.spotlight {
            SettingSwitch("Use \(commandSpace.text) for Dyno instead of Spotlight", isOn: preferences.replacesSpotlight)
            note(settings.replacesSpotlight && spotlight.failed ? "macOS did not let Dyno take \(commandSpace.text) over. Spotlight still opens with it."
                 : settings.replacesSpotlight ? "Spotlight gets it back when Dyno quits. Spotlight itself stays on."
                 : "Off: Spotlight keeps \(commandSpace.text)\(settings.shortcutEnabled ? ", and the launcher opens with \(settings.shortcut.text)" : "").")
        }
        SettingSwitch("Open the launcher with a shortcut", isOn: preferences.shortcutEnabled)
        if settings.shortcutEnabled {
            SettingRow("Shortcut") {
                ShortcutRecorder(text: Binding(get: { preferences.wrappedValue.shortcut.stored }, set: { if let new = KeyCombination(stored: $0) { preferences.wrappedValue.shortcut = new } else { preferences.wrappedValue.shortcutEnabled = false } }), conflict: { services.launcherConflict($0)?.explanation })
            }
            // Spotlight may have other keys on this Mac, and the user may choose those.
            if let spotlight = services.spotlight, settings.shortcut != commandSpace || !settings.quietSpotlight, spotlight.clashes(with: settings.shortcut) {
                SettingSwitch("Turn off Spotlight’s shortcut while Dyno runs", isOn: preferences.quietSpotlight)
                note(spotlight.failed ? "macOS did not let Dyno turn it off. Spotlight still opens with \(settings.shortcut.text)." : "It comes back when Dyno quits. Spotlight itself stays on.")
            }
        }
        note("Dyno refuses shortcuts that macOS or Dyno already uses\(services.spotlight == nil ? "" : ", except Spotlight’s"). macOS does not reveal which ones other apps hold, so if nothing happens, choose another.")
        SettingRow("Space around arranged windows") { DynoStepper(title: "Space around arranged windows", value: preferences.windowGap, range: 0...40, step: 4, text: "\(preferences.wrappedValue.windowGap) pt") }
        separator
        SettingRow("Order of results", titleIsRead: true) { Button("Forget what I use") { library.forgetAllUse() } }
        note("Dyno learns which results you choose. This stays on this Mac.")
        let hidden = library.library.commands.filter(\.value.hidden).keys.sorted()
        if !hidden.isEmpty {
            separator
            Text("Hidden from search").fontWeight(.medium)
            ForEach(hidden, id: \.self) { id in SettingRow(services.title(of: id) ?? id, titleIsRead: true) { Button("Show again") { library.edit { $0.configure(id) { $0.hidden = false } } } } }
        }
    }

    @ViewBuilder private var clipboardSettings: some View {
        SettingSwitch("Keep clipboard history", isOn: preferences.clipboardEnabled)
        if preferences.wrappedValue.clipboardEnabled {
            SettingSwitch("Pause", isOn: preferences.clipboardPaused)
            SettingRow("Keep at most") { DynoChoice(title: "Keep at most", choices: [50, 100, 200, 500, 1000].map { ("\($0) items", $0) }, selection: preferences.clipboardPolicy.maxItems) }
            SettingRow("Keep for") { DynoChoice(title: "Keep for", choices: [1, 7, 30, 90, 365].map { ($0 == 1 ? "1 day" : "\($0) days", $0) }, selection: preferences.clipboardPolicy.maxAgeDays) }
            SettingRow("Largest item") { DynoChoice(title: "Largest item", choices: [1, 5, 20, 50].map { ("\($0) MB", $0 * 1_000_000) }, selection: preferences.clipboardPolicy.maxBytes) }
            SettingRow("Use at most") { DynoChoice(title: "Use at most", choices: [100, 250, 500, 1000, 5000].map { ($0 < 1000 ? "\($0) MB" : "\($0 / 1000) GB", $0 * 1_000_000) }, selection: preferences.clipboardPolicy.maxTotalBytes) }
        }
        note("Text, links, pictures and files stay on this Mac, in a folder only you can read. They are never synced or exported. Items that apps mark as passwords or temporary are skipped. Pinned items stay until you remove them. When a limit is reached, the oldest other items go first.")
        separator
        SettingRow("Never record from", titleIsRead: true) { Button("Add an app…") { addExcluded() } }
        ForEach(preferences.wrappedValue.clipboardPolicy.excludedApps.sorted(), id: \.self) { bundle in
            // Apps that are not installed stay excluded without filling the list.
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                SettingRow(url.deletingPathExtension().lastPathComponent, titleIsRead: true) { Button("Remove") { preferences.wrappedValue.clipboardPolicy.excludedApps.remove(bundle) }.accessibilityLabel("Record from \(url.deletingPathExtension().lastPathComponent) again") }
            }
        }
        note("Common password managers are excluded from the start.")
        separator
        SettingRow("\(clipboard.timeline.entries.count) items kept, \(ByteText.storage(UInt64(clipboard.timeline.bytes)))", titleIsRead: true) { Button("Clear everything…") {
            services.model.perform(LauncherAction("Clear", "trash", confirmation: .init(title: "Clear clipboard history?", detail: "All items, pinned ones too, are deleted from this Mac for good.", button: "Clear"), after: .stay) { clipboard.clear() })
        }.disabled(clipboard.timeline.entries.isEmpty) }
    }
    private func addExcluded() {
        Task {
            await services.controller.whileHeldOpen {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.applicationBundle]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                if await panel.begin() == .OK, let url = panel.url, let bundle = Bundle(url: url)?.bundleIdentifier { preferences.wrappedValue.clipboardPolicy.excludedApps.insert(bundle) }
            }
        }
    }

    @ViewBuilder private var snippets: some View {
        SettingSwitch("Expand keywords while I type", isOn: Binding(get: { preferences.wrappedValue.expandSnippets }, set: { enabled in
            preferences.wrappedValue.expandSnippets = enabled
            if enabled, !Accessibility.isAllowed { Accessibility.request() }
        }))
        if preferences.wrappedValue.expandSnippets, !Accessibility.isAllowed {
            SettingRow("Waiting for permission", titleIsRead: true) { Button("Try again") { services.apply(); if !Accessibility.isAllowed { Accessibility.request() } } }
            note("Allow Dyno under Privacy & Security → Accessibility.")
        }
        note("To notice a keyword, Dyno looks at the last few letters you type, no more than the longest keyword needs. They are kept in memory only and never stored or sent. macOS does not pass on what you type in password fields.")
        separator
        Text("Placeholders").fontWeight(.medium)
        ForEach(PlaceholderText.reference, id: \.0) { item in
            HStack(alignment: .firstTextBaseline) { Text(item.0).font(.system(size: 12, design: .monospaced)).textSelection(.enabled); Spacer(); Text(item.1).foregroundStyle(DynoPalette.secondary).multilineTextAlignment(.trailing) }
        }
    }

    @ViewBuilder private var ai: some View {
        let settings = preferences.chat
        SettingRow("Service") {
            DynoChoice(title: "Service", choices: [("Off", nil)] + ChatProvider.allCases.map { ($0.title, $0) }, selection: settings.service)
                .onChange(of: settings.wrappedValue.service) { _, _ in key = ""; models = []; loadKeyState() }.onAppear(perform: loadKeyState)
        }
        if let service = settings.wrappedValue.service {
            SettingRow(service.needsKey ? "API key" : "API key, if the server needs one") {
                SecureField("API key", text: $key, prompt: Text(verbatim: "")).focused($focus, equals: "key").modifier(FieldFrame(focused: focus == "key", prompt: !key.isEmpty ? "" : hasKey ? "Saved in Keychain" : "Paste the key")).frame(width: 220).onSubmit { saveKey(service) }
                if hasKey, key.isEmpty { Button("Remove") { key = ""; saveKey(service) } } else { Button("Save") { saveKey(service) }.disabled(key.isEmpty) }
            }
            SettingRow("Address") { field("address", service.defaultAddress, Binding(get: { settings.wrappedValue.addresses[service.rawValue] ?? "" }, set: { settings.wrappedValue.addresses[service.rawValue] = $0 })) }
            SettingRow("Model") {
                field("model", service.defaultModel.isEmpty ? "Model name" : service.defaultModel, Binding(get: { settings.wrappedValue.models[service.rawValue] ?? "" }, set: { settings.wrappedValue.models[service.rawValue] = $0 }))
                if models.isEmpty { Button("Find models") { findModels() } }
                else { DynoChoice(title: "Models of this server", choices: models.map { ($0, $0) }, selection: Binding(get: { settings.wrappedValue.models[service.rawValue] ?? "" }, set: { settings.wrappedValue.models[service.rawValue] = $0 })) }
            }
            note("Your questions, and the selected text or clipboard that a command uses, go straight to \(service == .local ? "this server" : "this service") under your own account and its terms. Each use may cost you money there. Dyno adds no tracking and keeps conversations in memory until it quits.")
            if service == .anthropic { note("If the model declines a request, Anthropic may answer with another of its models.") }
        } else { note("Off. Nothing is sent anywhere. Choose a service to ask questions and to run AI commands on selected text.") }
        separator
        SettingRow("Dictation language") {
            DynoChoice(title: "Dictation language", choices: Dictation.languages.map { ($0.title, $0.value) }, selection: preferences.dictationLanguage)
        }
        note("Speech is recognised on this Mac, in languages macOS has an on-device model for.")
    }
    private func field(_ id: String, _ placeholder: String, _ text: Binding<String>) -> some View {
        TextField(placeholder, text: text, prompt: Text(verbatim: "")).focused($focus, equals: id).modifier(FieldFrame(focused: focus == id, prompt: text.wrappedValue.isEmpty ? placeholder : "")).frame(width: 240).accessibilityLabel(id.capitalized)
    }
    private func loadKeyState() { hasKey = preferences.wrappedValue.chat.service.map { KeyStore.exists($0.rawValue) } ?? false }
    private func saveKey(_ service: ChatProvider) {
        do { try KeyStore.write(key.trimmingCharacters(in: .whitespacesAndNewlines), service.rawValue); services.model.report(key.isEmpty ? "Key removed." : "Key saved in Keychain."); key = "" } catch { services.model.report(error.localizedDescription) }
        loadKeyState()
    }
    private func findModels() {
        Task { do { models = try await services.chat.models(preferences.wrappedValue.chat); if models.isEmpty { services.model.report("The server lists no models.") } } catch { services.model.report(error.localizedDescription) } }
    }

    @ViewBuilder private var tools: some View {
        folderRow("Script commands", preferences.scriptsFolder, "Choose the folder with your scripts.")
        note("Scripts with a title in their header appear in search. Dyno asks before the first run and again when a file changes. A script can do anything you can do on this Mac.")
        Text("#!/bin/bash\n# @dyno.title Today’s calendar week\n# @dyno.mode compact\ndate +%V").font(.system(size: 12, design: .monospaced)).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading).dynoSurface(radius: 9)
        separator
        folderRow("Screenshots", preferences.screenshotsFolder, "Choose the folder with your screenshots.")
        if preferences.wrappedValue.screenshotsFolder != nil { SettingRow("Recognised text", titleIsRead: true) { Button("Delete") { ScreenshotIndex.shared.clear(); services.model.report("Deleted.") } } }
        note("Dyno reads the text in these pictures on this Mac, while the screenshot page is open.")
    }
    private func folderRow(_ title: String, _ path: Binding<String?>, _ message: String) -> some View {
        SettingRow(title, titleIsRead: true) {
            if let current = path.wrappedValue { Text((current as NSString).abbreviatingWithTildeInPath).foregroundStyle(DynoPalette.secondary).lineLimit(1).truncationMode(.middle); Button("Stop using") { path.wrappedValue = nil } }
            Button("Choose…") { Task { if let folder = await services.chooseFolder(message) { path.wrappedValue = folder } } }
        }
    }

    @ViewBuilder private var sync: some View {
        folderRow("Sync folder", Binding(get: { preferences.wrappedValue.syncFolder }, set: { preferences.wrappedValue.syncFolder = $0; services.syncNow() }), "Choose a folder that all your Macs share, for example in iCloud Drive.")
        if preferences.wrappedValue.syncFolder != nil { SyncStatus(sync: services.sync, start: services.syncNow) }
        note("Snippets, quicklinks, layouts, AI commands, aliases and shortcuts are written to this folder as readable text. Do not keep passwords in snippets. API keys, clipboard history, notes and files are never included.")
        separator
        SettingRow("One file, by hand", titleIsRead: true) { Button("Export…") { services.exportLibrary() }; Button("Import…") { services.importLibrary() } }
    }

    @ViewBuilder private var mcpSettings: some View {
        SettingSwitch("Enable Local MCP Server", isOn: Binding(get: { store.state.preferences.mcpEnabled }, set: { store.state.preferences.mcpEnabled = $0; store.changed() }))
        SettingSwitch("Allow MCP tools to read clipboard history", isOn: Binding(get: { store.state.preferences.mcpAllowClipboard }, set: { store.state.preferences.mcpAllowClipboard = $0; store.changed() }))
            .disabled(!store.state.preferences.mcpEnabled)
        HStack(spacing: 8) {
            Circle().fill(store.mcpRunning ? Color.green : (store.state.preferences.mcpEnabled ? Color.orange : DynoPalette.secondary.opacity(0.4))).frame(width: 8, height: 8)
            Text(store.mcpRunning ? "Listening on local Unix socket · \(MCPCatalog.tools.count) tools ready" : (store.state.preferences.mcpEnabled ? (store.mcpError ?? "Starting…") : "Off · no local socket open"))
                .font(.system(size: 12.5)).foregroundStyle(DynoPalette.secondary)
        }
        note("Connect Claude Code, Codex, Antigravity, Cursor, or any MCP-compatible AI harness to Dyno. Everything runs strictly on this Mac over an owner-only Unix socket — no network ports are opened.")
        separator
        Text("Quick setup").fontWeight(.medium)
        HStack(spacing: 8) {
            Button("Copy Claude Code command") { services.output.copy(MCPSetupGuide.claudeCodeCommand()); services.model.report("Copied Claude Code command.") }
            Button("Copy Codex command") { services.output.copy(MCPSetupGuide.codexCommand()); services.model.report("Copied Codex command.") }
            Button("Copy JSON config") { services.output.copy(MCPSetupGuide.jsonSnippet()); services.model.report("Copied MCP JSON config.") }
        }
        Text(MCPSetupGuide.jsonSnippet()).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).dynoSurface(radius: 9)
        separator
        Text("Available tools (\(MCPCatalog.tools.count))").fontWeight(.medium)
        ForEach(MCPCatalog.tools, id: \.name) { tool in
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.name).font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(tool.description).font(.system(size: 11.5)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SyncStatus: View {
    @ObservedObject var sync: SyncService
    let start: () -> Void
    var body: some View {
        SettingRow(sync.summary, titleIsRead: true) { Button("Sync now", action: start).disabled(sync.state == .working) }
    }
}
