import AppKit
import DynoCore
import SwiftUI

/// Search over everything: an instant answer or micro-tool first, then ranked matches, screenshot OCR hits, and fallbacks.
@MainActor final class RootSource: LauncherSource {
    private unowned let services: LauncherServices
    private let appsOnly: Bool
    var changed: (() -> Void)?
    init(services: LauncherServices, appsOnly: Bool = false) { self.services = services; self.appsOnly = appsOnly }
    var prompt: String { appsOnly ? "Open an app" : "Search apps, commands, math, uuid, qr, b64…" }

    func activate() { services.currency.changed = { [weak self] in self?.changed?() } }

    var stateStamp: Int? {
        var hasher = Hasher()
        hasher.combine(appsOnly)
        hasher.combine(services.catalogVersion)
        hasher.combine(services.library.usageVersion)
        hasher.combine(services.store.calendar.events.first?.id)
        hasher.combine(Int(Date().timeIntervalSince1970 / 60))
        return hasher.finalize()
    }

    func sections(for query: String) -> [LauncherSection] {
        let library = services.library.library
        let entries = services.visibleEntries(appsOnly: appsOnly)
        let search = SearchQuery(query)
        guard !search.isEmpty else { return appsOnly ? [LauncherSection(title: "Apps", items: entries.map(\.item).withoutKind)] : home(entries, library) }
        let boosts = services.library.boosts(for: query)
        var matches: [(Int, Double)] = []
        matches.reserveCapacity(32)
        var best = 0.0
        for index in entries.indices {
            let entry = entries[index]
            if let base = search.score(entry.search) {
                let score = base + boosts[entry.item.id] + (entry.isApp ? 0.03 : 0)
                if score > best { best = score }
                matches.append((index, score))
            }
        }
        let threshold = best * 0.5
        let ranked = matches.filter { $0.1 > threshold }.sorted { ($0.1, entries[$1.0].item.title) > ($1.1, entries[$0.0].item.title) }.prefix(40).map { entries[$0.0].item }
        if appsOnly { return [LauncherSection(title: "", items: ranked.withoutKind)] }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            LauncherSection(title: "Answer", items: [answer(text), microTool(text), timer(text)].compactMap { $0 }),
            LauncherSection(title: "Results", items: ranked),
            LauncherSection(title: "Screenshots (OCR)", items: screenshotMatches(text)),
            LauncherSection(title: "Use this text", items: fallbacks(text))
        ]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "magnifyingglass", title: "Nothing found", detail: "No app matches “\(query)”.") }

    private func home(_ entries: [CatalogEntry], _ library: Library) -> [LauncherSection] {
        let byID = services.visibleByID()
        let favourites = entries.filter { library.settings(for: $0.item.id).favourite }.map(\.item)
        let taken = Set(favourites.map(\.id))
        let frequent = services.library.frequent().filter { !taken.contains($0) }.compactMap { byID[$0] }.prefix(6)
        let shown = taken.union(frequent.map(\.id))
        return [
            LauncherSection(title: "Up next", items: meeting().map { [$0] } ?? []),
            LauncherSection(title: "Favourites", items: favourites),
            LauncherSection(title: "Often used", items: Array(frequent)),
            LauncherSection(title: "Commands", items: entries.filter { CommandList.featured.contains($0.item.id) && !shown.contains($0.item.id) }.map(\.item).withoutKind)
        ]
    }
    private func meeting() -> LauncherItem? {
        guard let event = services.store.calendar.events.first(where: { $0.start.timeIntervalSinceNow < 1800 && $0.end > Date() }) else { return nil }
        return CalendarSource.item(event, services: services)
    }

    private func answer(_ text: String) -> LauncherItem? {
        guard text.count >= 2 else { return nil }
        let mayCalculate = text.contains(where: { $0.isNumber || "π=+-*/^%(".contains($0) })
            || text.range(of: "time in ", options: .caseInsensitive) != nil
            || text.range(of: "pi", options: .caseInsensitive) != nil
        guard mayCalculate else { return nil }
        let calculator = Calculator(rates: services.currency.rates)
        if calculator.needsRates(text) { services.currency.refreshIfNeeded() }
        if let answer = calculator.answer(text) {
            return LauncherItem(id: "answer", icon: .symbol("equal"), title: "\(answer.question) = \(answer.result)", subtitle: answer.detail, kind: "Answer", answer: answer) { [services] in
                [
                    LauncherAction("Copy answer", "doc.on.doc") { services.output.copy(answer.copyText) },
                    LauncherAction("Paste answer", "doc.on.clipboard") { try await services.output.paste(answer.copyText) },
                    LauncherAction("Copy calculation", "equal", shortcut: .command(Key.c, .shift)) { services.output.copy("\(answer.question) = \(answer.result)") }
                ]
            }
        }
        guard calculator.needsRates(text), services.currency.rates == nil, let problem = services.currency.problem else { return nil }
        return LauncherItem(id: "answer", icon: .symbol("wifi.exclamationmark"), title: "No exchange rates yet", subtitle: problem) { [services] in [LauncherAction("Try again", "arrow.clockwise", after: .reload) { await services.currency.refresh(now: Date()) }] }
    }

    /// Offline developer & daily micro-tools (uuid, pass, b64, url, sha256, json, qr, count, epoch).
    private func microTool(_ text: String) -> LauncherItem? {
        guard text.count >= 2, let result = MicroTools.evaluate(text) else { return nil }

        if result.isQRCode {
            let pngData = LocalFileTools.generateQRCodePNG(for: result.value, dimension: 512)
            let qrImage = pngData.flatMap { NSImage(data: $0) }
            return LauncherItem(
                id: result.id,
                icon: .symbol(result.symbol),
                title: result.title,
                subtitle: result.subtitle,
                kind: result.kind,
                detail: {
                    if let qrImage {
                        return LauncherDetail(content: .image(qrImage), facts: [("Type", "QR Code"), ("Characters", "\(result.value.count)")])
                    }
                    return LauncherDetail(content: .text(result.value), facts: [("Type", "QR Code")])
                }
            ) { [services] in
                [
                    LauncherAction("Copy QR image", "qrcode") {
                        guard let pngData, let image = NSImage(data: pngData) else { throw DynoError("Could not build QR image.") }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setData(pngData, forType: .png)
                        if let tiff = image.tiffRepresentation { NSPasteboard.general.setData(tiff, forType: .tiff) }
                        services.controller.show(notice: "Copied QR code image.")
                    },
                    LauncherAction("Save QR to Desktop", "square.and.arrow.down") {
                        guard let pngData else { throw DynoError("Could not build QR image.") }
                        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
                        let out = desktop.appendingPathComponent("Dyno-QR-\(Int(Date().timeIntervalSince1970)).png")
                        try pngData.write(to: out, options: .atomic)
                        NSWorkspace.shared.activateFileViewerSelecting([out])
                        services.controller.show(notice: "Saved \(out.lastPathComponent) to Desktop.")
                    },
                    LauncherAction("Copy text", "doc.on.doc") { services.output.copy(result.value) }
                ]
            }
        }

        let showsPreview = result.kind == "JSON" || result.value.count > 44
        var detailBlock: (@MainActor () -> LauncherDetail)? = nil
        if showsPreview {
            let content: LauncherDetail.Content = result.kind == "JSON" ? .code(result.value) : .text(result.value)
            let facts: [(String, String)] = [("Tool", result.kind), ("Characters", "\(result.value.count)")]
            detailBlock = { LauncherDetail(content: content, facts: facts) }
        }
        return LauncherItem(
            id: result.id,
            icon: .symbol(result.symbol),
            title: result.title,
            subtitle: result.subtitle,
            kind: result.kind,
            detail: detailBlock
        ) { [services] in
            var actions: [LauncherAction] = [
                LauncherAction("Copy", "doc.on.doc") { services.output.copy(result.value) }
            ]
            if let secondary = result.secondaryValue {
                actions.append(LauncherAction(result.secondaryLabel ?? "Copy alternate", "doc.on.doc") { services.output.copy(secondary) })
            }
            actions.append(LauncherAction("Paste", "doc.on.clipboard") { try await services.output.paste(result.value) })
            return actions
        }
    }

    /// Surfaces up to 3 already-indexed screenshot OCR matches directly inside root search.
    private func screenshotMatches(_ text: String) -> [LauncherItem] {
        guard text.count >= 3, services.preferences.screenshotsFolder != nil else { return [] }
        let entries = ScreenshotIndex.shared.entries
        guard !entries.isEmpty else { return [] }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let matched = entries.filter { _, entry in
            !entry.text.isEmpty && words.allSatisfy { entry.text.localizedCaseInsensitiveContains($0) }
        }.sorted { $0.value.changed > $1.value.changed }.prefix(3)

        return matched.map { path, entry in
            let url = URL(fileURLWithPath: path)
            let line = entry.text.split(separator: "\n").first { candidate in
                words.contains { candidate.localizedCaseInsensitiveContains($0) }
            }.map(String.init) ?? entry.changed.formatted(date: .abbreviated, time: .shortened)
            return LauncherItem(id: "ocr:\(path)", icon: .picture(url), title: url.lastPathComponent, subtitle: line, kind: "Screenshot OCR") { [services] in
                [
                    LauncherAction("Copy text", "text.viewfinder") { services.output.copy(entry.text) },
                    LauncherAction("Open screenshot", "arrow.up.forward.app") { NSWorkspace.shared.open(url) },
                    LauncherAction("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                ]
            }
        }
    }

    /// “timer 10 tea” starts a timer on the island.
    private func timer(_ text: String) -> LauncherItem? {
        guard text.count >= 7, text.prefix(5).lowercased() == "timer" else { return nil }
        guard let match = text.wholeMatch(of: #/(?i)timer\s+(\d{1,4})\s*(s|sec|seconds|m|min|minutes|h|hours?)?\s*(.*)/#), let amount = Double(match.1), amount > 0 else { return nil }
        let unit = match.2?.lowercased().first ?? "m"
        let minutes = unit == "s" ? amount / 60 : unit == "h" ? amount * 60 : amount
        guard minutes <= 1440 else { return nil }
        let name = match.3.isEmpty ? "Timer" : String(match.3)
        let length = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return LauncherItem(id: "timer", icon: .symbol("timer"), title: "Start a timer for \(length)", subtitle: match.3.isEmpty ? "" : name, kind: "Island") { [services] in
            [LauncherAction("Start", "timer") { services.store.addTimer(name: name, minutes: minutes); services.controller.show(notice: "\(name) runs for \(length).") }]
        }
    }

    private func fallbacks(_ text: String) -> [LauncherItem] {
        var items = [LauncherItem(id: "fallback:files", icon: .symbol("doc.text.magnifyingglass"), title: "Search files", kind: "Command") { [services] in [LauncherAction("Search files", "doc.text.magnifyingglass", after: .stay) { services.model.open(.files) }] }]
        if services.preferences.chat.service != nil {
            items.append(LauncherItem(id: "fallback:ask", icon: .symbol("bubble.left.and.text.bubble.right"), title: "Ask AI", kind: "AI") { [services] in [LauncherAction("Ask", "bubble.left.and.text.bubble.right", after: .stay) { services.chat.open(asking: text, services) }] })
        }
        for entry in services.visibleFallbacks() {
            guard let takesText = entry.takesText else { continue }
            items.append(LauncherItem(id: "fallback:\(entry.item.id)", icon: entry.item.icon, title: entry.item.title, kind: entry.item.kind) { [takesText(text)] })
        }
        return items
    }
}
