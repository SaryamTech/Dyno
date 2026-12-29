import AppKit
import DynoCore
import QuickLookThumbnailing
import SwiftUI

/// Finder icons, drawn once at the size they are shown.
@MainActor final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSString, NSImage>()
    private init() { cache.countLimit = 600 }

    func icon(for path: String, points: Int = 36) -> NSImage {
        let key = "\(points):\(path)" as NSString
        if let icon = cache.object(forKey: key) { return icon }
        let icon = Self.draw(NSWorkspace.shared.icon(forFile: path), points)
        cache.setObject(icon, forKey: key)
        return icon
    }
    /// A full icon carries many sizes and is slow to draw, so keep one bitmap of it.
    private static func draw(_ source: NSImage, _ points: Int) -> NSImage {
        let pixels = points * 2
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return source }
        bitmap.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        source.draw(in: NSRect(origin: .zero, size: bitmap.size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }
}

/// Pictures from disk in the size they are shown, decoded off the main thread. The cache has a limit in bytes.
@MainActor final class PictureCache {
    static let shared = PictureCache()
    private let cache = NSCache<NSString, NSImage>()
    private init() { cache.totalCostLimit = 32_000_000 }

    private func key(_ file: URL, _ pixels: Int) -> NSString { "\(pixels):\(file.path)" as NSString }
    func cached(_ file: URL, pixels: Int) -> NSImage? { cache.object(forKey: key(file, pixels)) }
    /// The picture, no longer than `pixels` on its longest side.
    func load(_ file: URL, pixels: Int) async -> NSImage? {
        if let image = cached(file, pixels: pixels) { return image }
        let small = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard !Task.isCancelled else { return nil }
            guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0 else {
                // Icons of extensions may be drawings, such as SVG, that ImageIO does not read.
                guard let drawing = NSImage(contentsOf: file), drawing.size.width > 0 else { return nil }
                let scale = CGFloat(pixels) / max(drawing.size.width, drawing.size.height)
                var area = CGRect(x: 0, y: 0, width: drawing.size.width * scale, height: drawing.size.height * scale)
                return drawing.cgImage(forProposedRect: &area, context: nil, hints: nil)
            }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
        }.value
        guard let small else { return nil }
        let image = NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height))
        cache.setObject(image, forKey: key(file, pixels), cost: small.bytesPerRow * small.height)
        return image
    }
    func removeAll() { cache.removeAllObjects() }
}

struct PictureView: View {
    let file: URL
    let pixels: Int
    /// With the file it belongs to, because the view may be given another one.
    @State private var loaded: (file: URL, image: NSImage?)?
    private var missing: Bool { loaded.map { $0.file == file && $0.image == nil } ?? false }
    var body: some View {
        Group {
            if let image = loaded?.file == file ? loaded?.image : PictureCache.shared.cached(file, pixels: pixels) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) }
            else { Image(systemName: missing ? "photo.badge.exclamationmark" : "photo").foregroundStyle(DynoPalette.secondary).opacity(missing ? 1 : 0.5) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: file) {
            let image = await PictureCache.shared.load(file, pixels: pixels)
            if !Task.isCancelled { loaded = (file, image) }
        }
    }
}

struct FilePreview: View {
    let url: URL
    @State private var made: (url: URL, image: NSImage?)?
    var body: some View {
        Group {
            if let made, made.url == url, let image = made.image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)) }
            else { Image(nsImage: IconCache.shared.icon(for: url.path, points: 96)).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 96) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Preview of \(url.lastPathComponent)")
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 312, height: 260), scale: 2, representationTypes: .thumbnail)
            let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            if !Task.isCancelled { made = (url, image) }
        }
    }
}

/// Markdown as answers and extensions use it: headings, lists, quotes, code blocks and inline styles.
struct MarkdownText: View {
    private enum Block { case heading(Int, String), paragraph(String), item(String, Int, String), code(String), quote(String), rule }
    private let blocks: [Block]
    init(_ source: String) { blocks = Self.blocks(source) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text): Text(Self.inline(text)).font(.system(size: level == 1 ? 19 : level == 2 ? 16 : 14, weight: .semibold)).padding(.top, 3).accessibilityAddTraits(.isHeader)
                case .paragraph(let text): Text(Self.inline(text)).lineSpacing(3)
                case .item(let mark, let depth, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 7) { Text(mark).foregroundStyle(DynoPalette.secondary).monospacedDigit(); Text(Self.inline(text)).lineSpacing(3) }.padding(.leading, CGFloat(depth) * 14)
                case .code(let text):
                    Text(text).font(.system(size: 12, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .dynoSurface(radius: 8)
                case .quote(let text): Text(Self.inline(text)).foregroundStyle(DynoPalette.secondary).padding(.leading, 10).overlay(alignment: .leading) { Capsule().fill(DynoPalette.ink.opacity(0.2)).frame(width: 2) }
                case .rule: Rectangle().fill(DynoPalette.hairline).frame(height: 1)
                }
            }
        }
        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
    private static func blocks(_ source: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var code: [String]?
        func flush() { if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] } }
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
            } else if code != nil { code?.append(line) }
            else if trimmed.isEmpty { flush() }
            else if let match = trimmed.wholeMatch(of: #/(#{1,6})\s+(.+)/#) { flush(); blocks.append(.heading(match.1.count, String(match.2))) }
            else if trimmed.wholeMatch(of: #/(?:-{3,}|\*{3,})/#) != nil { flush(); blocks.append(.rule) }
            else if let match = line.wholeMatch(of: #/(\s*)([-*+]|\d+[.)])\s+(.+)/#) {
                flush()
                blocks.append(.item("-*+".contains(String(match.2)) ? "•" : String(match.2), min(4, match.1.count / 2), String(match.3)))
            } else if trimmed.hasPrefix(">") { flush(); blocks.append(.quote(trimmed.dropFirst().trimmingCharacters(in: .whitespaces))) }
            else { paragraph.append(line) }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }
}

/// One field of a form. Snippets, quicklinks, questions before a command and extension forms all use it.
struct FormField: Identifiable {
    enum Kind {
        case line, text, secret, toggle, choice([(title: String, value: String)]), shortcut, note
        /// The value is the number of milliseconds since 1970, as JavaScript counts.
        case date
    }
    var id: String
    var kind: Kind
    var label: String
    var value = ""
    var placeholder = ""
    var help = ""
}

@MainActor final class FormModel: ObservableObject {
    @Published var values: [String: String]
    @Published var problem: String?
    @Published var fields: [FormField]
    /// Called when the user changes a field.
    var edited: (String, String) -> Void = { _, _ in }
    let button: String
    let submit: ([String: String]) throws -> Void
    let conflict: ((KeyCombination) -> String?)?
    private var saved: [String: String]
    private var touched = false
    /// The user has typed something that would be lost.
    var isEdited: Bool { touched && values != saved }

    init(_ fields: [FormField], button: String, conflict: ((KeyCombination) -> String?)? = nil, submit: @escaping ([String: String]) throws -> Void) {
        self.fields = fields; self.button = button; self.conflict = conflict; self.submit = submit
        saved = Dictionary(fields.map { ($0.id, $0.value) }) { first, _ in first }
        values = saved
    }
    func change(_ id: String, to value: String) {
        guard values[id] != value else { return }
        values[id] = value
        touched = true
        edited(id, value)
    }
    func send() {
        do { problem = nil; try submit(values); saved = values } catch { problem = error.localizedDescription }
    }
}

struct FormView: View {
    @ObservedObject var model: FormModel
    @FocusState private var focus: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { ForEach(model.fields) { row($0) } }.padding(.horizontal, 26).padding(.vertical, 20)
            }
            HStack {
                if let problem = model.problem { Label(problem, systemImage: "exclamationmark.circle").font(.system(size: 12, weight: .medium)).lineLimit(3) }
                Spacer()
                Button { model.send() } label: { HStack(spacing: 8) { Text(model.button); Text("⌘↩").opacity(0.7) } }.buttonStyle(DynoPrimaryButtonStyle()).keyboardShortcut(.return, modifiers: .command)
            }.padding(.horizontal, 26).padding(.vertical, 12)
        }
        .task { focus = model.fields.first { if case .note = $0.kind { return false }; return true }?.id }
    }

    private func binding(_ id: String) -> Binding<String> { Binding(get: { model.values[id] ?? "" }, set: { model.change(id, to: $0) }) }

    private func prompt(_ field: FormField) -> String { (model.values[field.id] ?? "").isEmpty ? field.placeholder : "" }

    @ViewBuilder private func row(_ field: FormField) -> some View {
        if case .note = field.kind { Text(field.label).foregroundStyle(DynoPalette.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
        else {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(field.label).foregroundStyle(DynoPalette.secondary).frame(width: 130, alignment: .trailing).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    control(field).accessibilityLabel(field.label)
                    if !field.help.isEmpty { Text(field.help).font(.system(size: 11.5)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    @ViewBuilder private func control(_ field: FormField) -> some View {
        switch field.kind {
        case .line: TextField(field.label, text: binding(field.id), prompt: Text(verbatim: "")).focused($focus, equals: field.id).onSubmit { model.send() }.modifier(FieldFrame(focused: focus == field.id, prompt: prompt(field)))
        case .secret: SecureField(field.label, text: binding(field.id), prompt: Text(verbatim: "")).focused($focus, equals: field.id).onSubmit { model.send() }.modifier(FieldFrame(focused: focus == field.id, prompt: prompt(field)))
        case .text: TextEditor(text: binding(field.id)).font(.system(size: 13)).scrollContentBackground(.hidden).focused($focus, equals: field.id).tabLeavesEditor().frame(height: 120).padding(.horizontal, -5).modifier(FieldFrame(focused: focus == field.id))
        case .toggle: Toggle(field.placeholder, isOn: Binding(get: { model.values[field.id] == "true" }, set: { model.change(field.id, to: $0 ? "true" : "false") })).toggleStyle(DynoSwitchStyle())
        case .choice(let choices): DynoChoice(title: field.label, choices: choices.map { ($0.title, $0.value) }, selection: binding(field.id))
        case .shortcut: ShortcutRecorder(text: binding(field.id), conflict: model.conflict)
        case .date:
            DatePicker(field.label, selection: Binding(get: { Double(model.values[field.id] ?? "").map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date() }, set: { model.change(field.id, to: "\(Int($0.timeIntervalSince1970 * 1000))") })).labelsHidden().datePickerStyle(.field).fixedSize().dynoFocusCue()
        case .note: EmptyView()
        }
    }
}

extension KeyCombination {
    /// A plain form for text fields, such as “49:6”.
    var stored: String { "\(key):\(modifiers.rawValue)" }
    init?(stored: String) {
        let parts = stored.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(key: parts[0], modifiers: .init(rawValue: parts[1]))
    }
}

/// Click, then press the wanted keys. Escape stops, Delete removes the shortcut.
struct ShortcutRecorder: View {
    @Environment(\.dynoAccent) private var accent
    @Binding var text: String
    var conflict: ((KeyCombination) -> String?)?
    @State private var recording = false
    @State private var problem: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Button { recording ? stop() : start() } label: {
                    Text(recording ? "Press the keys…" : KeyCombination(stored: text)?.symbols.joined(separator: " ") ?? "None")
                        .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(recording ? accent.color : DynoPalette.ink)
                        .frame(minWidth: 116).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(DynoPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(recording ? accent.color : DynoPalette.hairline, lineWidth: recording ? 1.5 : 1))
                        .contentShape(Rectangle())
                }.buttonStyle(DynoPlainButtonStyle(radius: 9, outset: 2)).accessibilityLabel("Shortcut").accessibilityValue(KeyCombination(stored: text)?.text ?? "None")
                if !text.isEmpty, !recording { Button("Remove") { text = ""; problem = nil } }
            }
            if let problem { Text(problem).font(.system(size: 11.5)).foregroundStyle(accent.color) }
        }
        .onDisappear { stop() }
    }
    private func start() {
        problem = nil
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let combination = KeyCombination(event)
            if combination.modifiers.isEmpty, combination.key == Key.escape { stop(); return nil }
            if combination.modifiers.isEmpty, combination.key == Key.delete { text = ""; stop(); return nil }
            if let reason = conflict?(combination) { problem = "\(combination.text): \(reason)"; return nil }
            text = combination.stored
            problem = nil
            stop()
            return nil
        }
    }
    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
