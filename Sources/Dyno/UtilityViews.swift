import AppKit
import DynoCore
import SwiftUI
import UniformTypeIdentifiers

struct MediaView: View {
    @EnvironmentObject private var media: MediaService
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DynoCard { IslandPlayerView() }
            DynoCard("Sound") { VolumeControl(showsDevice: true) }
            DynoCard("Source") {
                HStack(spacing: 10) {
                    DynoChoice(title: "Source", choices: MediaBrowser.allCases.map { ($0.rawValue, $0) }, selection: $media.browser).disabled(media.connected && media.browser != .system)
                    Spacer(minLength: 0)
                    if media.busy { ProgressView().controlSize(.small) }
                    Button(media.connected ? (media.browser == .system ? "Pause detection" : "Disconnect") : (media.browser == .system ? "Resume detection" : "Connect")) {
                        if media.connected { media.disconnect() } else { Task { await media.connect() } }
                    }.buttonStyle(DynoButtonStyle())
                    IconButton(symbol: "arrow.clockwise", label: "Look for media again") { Task { await media.refresh() } }.disabled(!media.connected || media.busy)
                }
                Text(media.browser == .system
                     ? "Follows whatever macOS shows under Now Playing, from browsers and music apps alike. Nothing to install."
                     : "Open a video in Safari or Chrome, then connect. Dyno reads the title, the channel and whether it plays, after you allow it. The browser’s JavaScript permission is required.")
                    .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
                if let error = media.error { Label(error, systemImage: "exclamationmark.triangle").font(.system(size: 12)).textSelection(.enabled) }
                if media.browser != .system { Link("Open YouTube", destination: URL(string: "https://www.youtube.com")!).buttonStyle(DynoLinkStyle()).font(.system(size: 12)) }
            }
        }
    }
}

/// The output volume of the Mac, for the controls and the media page.
struct VolumeControl: View {
    @EnvironmentObject private var system: SystemService
    var showsDevice = false
    var body: some View {
        HStack(spacing: 10) {
            if showsDevice, !system.outputName.isEmpty { Text(system.outputName).font(.system(size: 13)).lineLimit(1).frame(maxWidth: 190, alignment: .leading).fixedSize(horizontal: true, vertical: false) }
            Image(systemName: system.hasVolumeControl && system.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").foregroundStyle(DynoPalette.secondary).frame(width: 18).accessibilityHidden(true)
            if system.hasVolumeControl {
                DynoSlider(title: "Output volume", value: Binding(get: { Double(system.volume) }, set: { system.setVolume(Float($0)) }), range: 0...1, step: 0.05, spoken: "\(Int((system.volume * 100).rounded())) percent")
                if showsDevice { Text("\(Int((system.volume * 100).rounded()))%").font(.system(size: 12)).monospacedDigit().foregroundStyle(DynoPalette.secondary).frame(width: 36, alignment: .trailing) }
            } else { Text("This device sets its own volume.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary) }
        }
    }
}

struct ShelfView: View {
    @EnvironmentObject private var store: DynoStore
    @State private var clearConfirmation = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Text("Drop files onto the island. Dyno keeps a copy and leaves the original alone. Drag a row out to use it.")
                    .font(.system(size: 13)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if store.fileImportCount > 0 { ProgressView().controlSize(.small).help("Importing \(store.fileImportCount) files") }
                if !store.state.shelf.isEmpty { Button("Clear…") { clearConfirmation = true }.buttonStyle(DynoButtonStyle()).fixedSize() }
                Button("Add files…") { store.chooseFiles() }.buttonStyle(DynoPrimaryButtonStyle()).fixedSize()
            }
            if store.state.shelf.isEmpty {
                DynoCard { EmptyFeature(symbol: "tray.and.arrow.down", title: "Your temporary landing pad.", detail: "Files, folders, screenshots—give them a place between places.") }
            }
            ForEach(store.state.shelf) { item in
                DynoCard {
                    HStack(spacing: 12) {
                        Image(nsImage: IconCache.shared.icon(for: store.shelfFile(item).path)).resizable().frame(width: 34, height: 34)
                        Text(item.filename).lineLimit(1)
                        Spacer()
                        IconButton(symbol: "arrow.up.forward.app", label: "Open file in its default app") { NSWorkspace.shared.open(store.shelfFile(item)) }
                        ShareLink(item: store.shelfFile(item)) {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30).background(DynoPalette.elevated, in: Circle()).contentShape(Circle())
                        }.buttonStyle(DynoPlainButtonStyle(radius: 15, outset: 2)).help("Share file")
                        IconButton(symbol: "folder", label: "Reveal copy in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.shelfFile(item)]) }
                        IconButton(symbol: "xmark", label: "Remove shelf copy") { store.removeShelfItem(item) }
                    }
                }.onDrag { NSItemProvider(contentsOf: store.shelfFile(item)) ?? NSItemProvider() }
            }
        }
        .confirmationDialog("Delete all Dyno shelf copies? Your original files are not affected.", isPresented: $clearConfirmation) {
            Button("Clear shelf", role: .destructive) { for item in store.state.shelf { store.removeShelfItem(item) } }
        }
    }
}

struct NotesView: View {
    @EnvironmentObject private var store: DynoStore
    @State private var newTask = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DynoCard("Scratchpad") {
                TextEditor(text: $store.state.notes)
                    .font(.system(size: 14)).scrollContentBackground(.hidden).frame(minHeight: 120).padding(.horizontal, -5).tabLeavesEditor().dynoFocusCue(radius: 8)
                    .onChange(of: store.state.notes) { _, _ in store.changed() }
                Text("Saved locally on this Mac.").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
            }
            DynoCard("Small steps") {
                HStack {
                    DynoTextField("Add something to do", text: $newTask).onSubmit { addTask() }
                    Button("Add") { addTask() }.buttonStyle(DynoPrimaryButtonStyle()).disabled(newTask.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach($store.state.checklist) { $item in
                    HStack {
                        Toggle(isOn: $item.done) { Text(item.title).strikethrough(item.done).foregroundStyle(item.done ? DynoPalette.secondary : DynoPalette.ink) }
                            .toggleStyle(DynoCheckStyle()).onChange(of: item.done) { _, _ in store.changed() }
                        Spacer()
                        IconButton(symbol: "xmark", label: "Remove task") { store.state.checklist.removeAll { $0.id == item.id }; store.changed() }
                    }
                }
                if store.state.checklist.contains(where: \.done) {
                    Button("Clear completed") { store.state.checklist.removeAll(where: \.done); store.changed() }.buttonStyle(DynoPlainButtonStyle()).foregroundStyle(DynoPalette.secondary)
                }
            }
        }
    }
    private func addTask() {
        store.addTask(newTask)
        newTask = ""
    }
}
