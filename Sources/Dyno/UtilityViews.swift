import AppKit
import DynoCore
import SwiftUI
import UniformTypeIdentifiers

/// The output volume of the Mac, used in the Controls drawer.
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
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @State private var clearConfirmation = false

    private var pdfItems: [ShelfItem] { store.state.shelf.filter { LocalFileTools.isPDF(store.shelfFile($0)) } }
    private var imageItems: [ShelfItem] { store.state.shelf.filter { LocalFileTools.isImage(store.shelfFile($0)) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Text("Drop files onto the notch. Drag rows out, preview with Quick Look, or run private offline PDF & image tools.")
                    .font(.system(size: 12.5)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if store.fileImportCount > 0 || store.shelfBusy { ProgressView().controlSize(.small).help("Working on shelf files") }
                if !store.state.shelf.isEmpty { Button("Clear…") { clearConfirmation = true }.buttonStyle(DynoButtonStyle()).fixedSize() }
                Button("Add files…") { store.chooseFiles() }.buttonStyle(DynoPrimaryButtonStyle()).fixedSize()
            }

            if pdfItems.count >= 2 || !imageItems.isEmpty {
                HStack(spacing: 8) {
                    if pdfItems.count >= 2 {
                        Button {
                            let urls = pdfItems.map { store.shelfFile($0) }
                            store.runShelfTool({ _ in "Merged \(urls.count) PDFs onto the shelf." }) { dir in
                                let out = dir.appendingPathComponent("Merged-\(urls.count)-PDFs.pdf")
                                return [try LocalFileTools.mergePDFs(urls, to: out)]
                            }
                        } label: {
                            Label("Merge \(pdfItems.count) PDFs", systemImage: "doc.on.doc.fill")
                        }.buttonStyle(DynoButtonStyle()).disabled(store.shelfBusy)
                    }
                    if !imageItems.isEmpty {
                        Button {
                            let urls = imageItems.map { store.shelfFile($0) }
                            store.runShelfTool({ _ in "Combined \(urls.count) \(urls.count == 1 ? "image" : "images") into a PDF." }) { dir in
                                let out = dir.appendingPathComponent("Images-\(urls.count).pdf")
                                return [try LocalFileTools.imagesToPDF(urls, to: out)]
                            }
                        } label: {
                            Label("Images → PDF (\(imageItems.count))", systemImage: "doc.richtext")
                        }.buttonStyle(DynoButtonStyle()).disabled(store.shelfBusy)
                    }
                    Spacer(minLength: 0)
                }
            }

            if store.state.shelf.isEmpty {
                DynoCard { EmptyFeature(symbol: "tray.and.arrow.down", title: "Your drop shelf & file workbench.", detail: "Drop screenshots, images, or PDFs onto the notch to stage, compress, convert, strip EXIF, merge, or share offline.") }
            }

            ForEach(store.state.shelf) { item in
                let url = store.shelfFile(item)
                let sizeText = ByteText.storage(UInt64(max(0, LocalFileTools.fileSize(at: url))))
                DynoCard {
                    HStack(spacing: 10) {
                        Image(nsImage: IconCache.shared.icon(for: url.path)).resizable().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.filename).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            Text(sizeText).font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        if LocalFileTools.isImage(url) || LocalFileTools.isPDF(url) {
                            fileToolsMenu(item: item, url: url)
                        }
                        IconButton(symbol: "eye", label: "Quick Look preview") { ShelfQuickLook.shared.preview(url) }
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30).background(DynoPalette.elevated, in: Circle()).contentShape(Circle())
                        }.buttonStyle(DynoPlainButtonStyle(radius: 15, outset: 2)).help("Share file")
                        IconButton(symbol: "folder", label: "Reveal copy in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        IconButton(symbol: "xmark", label: "Remove shelf copy") { store.removeShelfItem(item) }
                    }
                }.onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
            }
        }
        .confirmationDialog("Delete all Dyno shelf copies? Your original files are not affected.", isPresented: $clearConfirmation) {
            Button("Clear shelf", role: .destructive) { for item in store.state.shelf { store.removeShelfItem(item) } }
        }
    }

    @ViewBuilder
    private func fileToolsMenu(item: ShelfItem, url: URL) -> some View {
        Menu {
            if LocalFileTools.isImage(url) {
                Button("Compress image") {
                    let before = LocalFileTools.fileSize(at: url)
                    store.runShelfTool({ urls in Self.savingsMessage("Compressed", before: before, after: urls.first.map(LocalFileTools.fileSize) ?? before) }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-compressed.jpg")
                        return [try LocalFileTools.compressImage(at: url, quality: 0.72, destination: out)]
                    }
                }
                Menu("Convert format") {
                    ForEach(LocalFileTools.ImageFormat.allCases, id: \.self) { fmt in
                        Button("To \(fmt.rawValue.uppercased())") {
                            store.runShelfTool({ _ in "Converted to \(fmt.rawValue.uppercased())." }) { dir in
                                let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent).\(fmt.fileExtension)")
                                return [try LocalFileTools.convertImage(at: url, to: fmt, destination: out)]
                            }
                        }
                    }
                }
                Menu("Resize") {
                    ForEach([1920, 1280, 800], id: \.self) { dim in
                        Button("Max \(dim) px") {
                            store.runShelfTool({ _ in "Resized to max \(dim)px." }) { dir in
                                let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-\(dim)px.\(url.pathExtension)")
                                return [try LocalFileTools.resizeImage(at: url, maxDimension: dim, destination: out)]
                            }
                        }
                    }
                }
                Button("Strip EXIF / GPS metadata") {
                    store.runShelfTool({ _ in "Stripped image metadata." }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-clean.\(url.pathExtension)")
                        return [try LocalFileTools.stripMetadata(at: url, destination: out)]
                    }
                }
                Divider()
                Button("Copy text (OCR)") {
                    Task {
                        do {
                            let text = try await Task.detached(priority: .userInitiated) { try LocalFileTools.recognizeText(at: url) }.value
                            guard !text.isEmpty else { store.showToast("No text found in \(item.filename)."); return }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            store.showToast("Copied \(text.count) characters of text.")
                        } catch { store.showToast(error.localizedDescription) }
                    }
                }
            }
            if LocalFileTools.isPDF(url) {
                Button("Compress PDF") {
                    let before = LocalFileTools.fileSize(at: url)
                    store.runShelfTool({ urls in Self.savingsMessage("Compressed PDF", before: before, after: urls.first.map(LocalFileTools.fileSize) ?? before) }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-compressed.pdf")
                        return [try LocalFileTools.compressPDF(at: url, quality: 0.65, destination: out)]
                    }
                }
                Button("Export pages as PNGs") {
                    store.runShelfTool({ urls in "Exported \(urls.count) PNG \(urls.count == 1 ? "page" : "pages") to the shelf." }) { dir in
                        try LocalFileTools.pdfToImages(at: url, toFolder: dir)
                    }
                }
                Button("Extract first page") {
                    store.runShelfTool({ _ in "Extracted page 1." }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-p1.pdf")
                        return [try LocalFileTools.splitPDF(at: url, fromPage: 1, toPage: 1, destination: out)]
                    }
                }
                Button("Inspect PDF info") {
                    do {
                        let info = try LocalFileTools.pdfInfo(at: url)
                        store.showToast("\(info.pageCount) \(info.pageCount == 1 ? "page" : "pages") · \(ByteText.storage(UInt64(max(0, info.bytes))))")
                    } catch { store.showToast(error.localizedDescription) }
                }
            }
        } label: {
            Image(systemName: "wand.and.stars").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent.color)
                .frame(width: 30, height: 30)
                .background(accent.color.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .help("Offline file tools")
        .accessibilityLabel("Offline file tools for \(item.filename)")
        .disabled(store.shelfBusy)
    }

    nonisolated private static func savingsMessage(_ prefix: String, before: Int64, after: Int64) -> String {
        guard before > 0 else { return "\(prefix) (\(ByteText.storage(UInt64(max(0, after)))))." }
        let saved = Int(((Double(before - after) / Double(before)) * 100).rounded())
        if saved > 0 {
            return "\(prefix) · saved \(saved)% (\(ByteText.storage(UInt64(max(0, after)))))."
        }
        return "\(prefix) · \(ByteText.storage(UInt64(max(0, after))))."
    }
}

struct NotesView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var calendar: CalendarService
    @State private var newTask = ""
    @State private var newReminder = ""

    private var parsedPreview: ParsedTask { NaturalTask.parse(newTask) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DynoCard("Scratchpad") {
                TextEditor(text: $store.state.notes)
                    .font(.system(size: 14)).scrollContentBackground(.hidden).frame(minHeight: 110).padding(.horizontal, -5).tabLeavesEditor().dynoFocusCue(radius: 8)
                    .onChange(of: store.state.notes) { _, _ in store.changed() }
                Text("Saved locally on this Mac.").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
            }
            DynoCard("Tasks") {
                HStack {
                    DynoTextField("Add a task (e.g. Call Alex tomorrow 5pm)", text: $newTask).onSubmit { addTask() }
                    Button("Add") { addTask() }.buttonStyle(DynoPrimaryButtonStyle()).disabled(newTask.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let due = parsedPreview.dueAt, !newTask.trimmingCharacters(in: .whitespaces).isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock").font(.system(size: 11))
                        Text("\(parsedPreview.title) · \(due.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(accent.color)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(accent.color.opacity(0.10), in: Capsule())
                }
                ForEach($store.state.checklist) { $item in
                    HStack {
                        Toggle(isOn: $item.done) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).strikethrough(item.done).foregroundStyle(item.done ? DynoPalette.secondary : DynoPalette.ink)
                                if let due = item.dueAt {
                                    Text(due.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 11)).foregroundStyle(due < store.now && !item.done ? accent.color : DynoPalette.secondary)
                                }
                            }
                        }
                        .toggleStyle(DynoCheckStyle()).onChange(of: item.done) { _, _ in store.changed() }
                        Spacer()
                        IconButton(symbol: "xmark", label: "Remove task") { store.state.checklist.removeAll { $0.id == item.id }; store.changed() }
                    }
                }
                if store.state.checklist.contains(where: \.done) {
                    Button("Clear completed") { store.state.checklist.removeAll(where: \.done); store.changed() }.buttonStyle(DynoPlainButtonStyle()).foregroundStyle(DynoPalette.secondary)
                }
            }
            DynoCard("Apple Reminders") {
                if calendar.remindersAllowed {
                    HStack {
                        DynoTextField("New reminder (e.g. Pay rent friday 10am)", text: $newReminder).onSubmit { addReminder() }
                        Button("Add") { addReminder() }.buttonStyle(DynoButtonStyle()).disabled(newReminder.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if calendar.reminders.isEmpty {
                        Text("No reminders due in the next 24 hours.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                    }
                    ForEach(calendar.reminders) { reminder in
                        Button { calendar.completeReminder(reminder) } label: {
                            Label(reminder.title, systemImage: "circle").frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(DynoPlainButtonStyle())
                    }
                } else {
                    HStack {
                        Label("View, add, and complete Apple Reminders here.", systemImage: "checklist").foregroundStyle(DynoPalette.secondary)
                        Spacer()
                        Button("Connect Reminders") { Task { await calendar.requestReminders() } }.buttonStyle(DynoButtonStyle())
                    }
                }
                if let error = calendar.error { Text(error).foregroundStyle(DynoPalette.ink).font(.system(size: 12)) }
            }
        }
    }

    private func addTask() {
        store.addTask(newTask)
        newTask = ""
    }

    private func addReminder() {
        let parsed = NaturalTask.parse(newReminder)
        guard !parsed.title.isEmpty else { return }
        calendar.addReminder(title: parsed.title, dueAt: parsed.dueAt)
        newReminder = ""
    }
}
