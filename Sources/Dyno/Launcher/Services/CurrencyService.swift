import DynoCore
import Foundation

/// The European Central Bank's reference rates, fetched when a currency is first converted and then once a day.
@MainActor final class CurrencyService {
    private struct Saved: Codable { var rates: CurrencyRates; var fetchedAt: Date }
    private static let address = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!
    private(set) var rates: CurrencyRates?
    private(set) var problem: String?
    var changed: () -> Void = {}
    private var fetchedAt = Date.distantPast
    private var nextAttempt = Date.distantPast
    private var loading = false
    private let file: URL
    private let load: (URLRequest) async throws -> (Data, URLResponse)

    init(folder: URL = DynoFolders.support.appendingPathComponent("Launcher", isDirectory: true), load: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) {
        file = folder.appendingPathComponent("rates.json")
        self.load = load
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) { rates = saved.rates; fetchedAt = saved.fetchedAt }
    }
    /// Asks for new rates when the ones at hand are older than half a day. What the user typed is never part of the request.
    func refreshIfNeeded(now: Date = Date()) {
        guard !loading, now.timeIntervalSince(fetchedAt) > 43200, now >= nextAttempt else { return }
        loading = true
        nextAttempt = now.addingTimeInterval(60)
        Task { await refresh(now: now); loading = false; changed() }
    }
    func refresh(now: Date) async {
        do {
            let (data, response) = try await load(URLRequest(url: Self.address, timeoutInterval: 15))
            guard (response as? HTTPURLResponse)?.statusCode == 200, let fresh = CurrencyRates(ecbXML: data) else { throw DynoError("The European Central Bank sent an unexpected answer.") }
            rates = fresh
            fetchedAt = now
            problem = nil
            try? DynoFolders.writePrivate(JSONEncoder().encode(Saved(rates: fresh, fetchedAt: now)), to: file)
        } catch { problem = "Exchange rates are not available: \(error.localizedDescription)" }
    }
}
