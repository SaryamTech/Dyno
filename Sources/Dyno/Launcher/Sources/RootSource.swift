import AppKit
import DynoCore
import SwiftUI

/// Search over everything: an answer first, then the best matches, then what else can be done with the text.
@MainActor final class RootSource: LauncherSource {
    private unowned let services: LauncherServices
    private let appsOnly: Bool
    var changed: (() -> Void)?
    init(services: LauncherServices, appsOnly: Bool = false) { self.services = services; self.appsOnly = appsOnly }
    var prompt: String { appsOnly ? "Open an app" : "What would you like to do?" }

    func activate() { services.currency.changed = { [weak self] in self?.changed?() } }

    func sections(for query: String) -> [LauncherSection] {
        let library = services.library.library
        let entries = services.entries().filter { (!appsOnly || $0.isApp) && !library.settings(for: $0.item.id).hidden }
        let search = SearchQuery(query)
        guard !search.isEmpty else { return appsOnly ? [LauncherSection(title: "Apps", items: entries.map(\.item).withoutKind)] : home(entries, library) }
        let boosts = services.library.usage.boosts(for: query)
        // Sorting places in the list instead of whole entries saves copying them.
        let matches = entries.indices.compactMap { index -> (Int, Double)? in
            let entry = entries[index]
            return search.score(entry.search).map { (index, $0 + boosts[entry.item.id] + (entry.isApp ? 0.03 : 0)) }
        }
        // A scattered match is only worth showing when nothing better was found.
        let best = matches.map(\.1).max() ?? 0
        let ranked = matches.filter { $0.1 > best * 0.5 }.sorted { ($0.1, entries[$1.0].item.title) > ($1.1, entries[$0.0].item.title) }.prefix(40).map { entries[$0.0].item }
        if appsOnly { return [LauncherSection(title: "", items: ranked.withoutKind)] }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            LauncherSection(title: "Answer", items: [answer(text), timer(text)].compactMap { $0 }),
            LauncherSection(title: "Results", items: ranked),
            LauncherSection(title: "Use this text", items: fallbacks(text, entries, library))
        ]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "magnifyingglass", title: "Nothing found", detail: "No app matches “\(query)”.") }

    private func home(_ entries: [CatalogEntry], _ library: Library) -> [LauncherSection] {
        let byID = Dictionary(entries.map { ($0.item.id, $0.item) }) { first, _ in first }
        let favourites = entries.filter { library.settings(for: $0.item.id).favourite }.map(\.item)
        let taken = Set(favourites.map(\.id))
        let frequent = services.library.usage.frequent().filter { !taken.contains($0) }.compactMap { byID[$0] }.prefix(6)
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
    /// “timer 10 tea” starts a timer on the island.
    private func timer(_ text: String) -> LauncherItem? {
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
    private func fallbacks(_ text: String, _ entries: [CatalogEntry], _ library: Library) -> [LauncherItem] {
        var items = [LauncherItem(id: "fallback:files", icon: .symbol("doc.text.magnifyingglass"), title: "Search files", kind: "Command") { [services] in [LauncherAction("Search files", "doc.text.magnifyingglass", after: .stay) { services.model.open(.files) }] }]
        if services.preferences.chat.service != nil {
            items.append(LauncherItem(id: "fallback:ask", icon: .symbol("bubble.left.and.text.bubble.right"), title: "Ask AI", kind: "AI") { [services] in [LauncherAction("Ask", "bubble.left.and.text.bubble.right", after: .stay) { services.chat.open(asking: text, services) }] })
        }
        for entry in entries {
            guard library.settings(for: entry.item.id).fallback, let takesText = entry.takesText else { continue }
            items.append(LauncherItem(id: "fallback:\(entry.item.id)", icon: entry.item.icon, title: entry.item.title, kind: entry.item.kind) { [takesText(text)] })
        }
        return items
    }
}
