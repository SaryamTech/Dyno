import AppKit
import DynoCore
import SwiftUI

/// Tells people about a new version. It never downloads or installs anything: the button opens the page of the release.
extension DynoStore {
    private var metadata: ReleaseMetadata { LegalDocuments.configuration }

    var availableUpdate: String? {
        state.preferences.latestVersion.flatMap { AppUpdate.isNewer($0, than: metadata.version) ? $0 : nil }
    }
    /// For the island. Dismissing it is good for this version only.
    var updateNotice: String? { availableUpdate.flatMap { $0 == state.preferences.dismissedUpdate ? nil : $0 } }
    func dismissUpdate() { state.preferences.dismissedUpdate = availableUpdate; changed() }
    func openUpdatePage() { NSWorkspace.shared.open(AppUpdate.page(metadata.updateRepository)) }

    /// Nothing is asked before the terms are accepted, when it is switched off, or by a development build.
    func checkForUpdateIfDue(_ now: Date) {
        guard metadata.publicRelease, !needsOnboarding, state.preferences.checkForUpdates, now >= nextUpdateCheck, AppUpdate.isDue(last: state.preferences.updateCheckedAt, now: now) else { return }
        // Without an answer, an hour later is soon enough.
        nextUpdateCheck = now.addingTimeInterval(3600)
        Task { await checkForUpdate(now: now) }
    }
    /// Returns what to say to someone who asked.
    @discardableResult func checkForUpdate(now: Date = Date(), load: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession(configuration: .ephemeral).data(for: $0) }) async -> String {
        var request = URLRequest(url: AppUpdate.question(metadata.updateRepository), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Dyno", forHTTPHeaderField: "User-Agent") // GitHub wants one. The version stays out of it.
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await load(request), let status = (response as? HTTPURLResponse)?.statusCode else { return "GitHub could not be reached." }
        // 404: nothing has been released there.
        guard status == 404 || status == 200 else { return "GitHub did not answer as expected. Try again later." }
        if status == 200 {
            guard let version = AppUpdate.version(in: data) else { return "GitHub did not answer as expected. Try again later." }
            state.preferences.latestVersion = version
        }
        state.preferences.updateCheckedAt = now
        changed()
        return availableUpdate.map { "Dyno \($0) is available." } ?? "This is the newest version."
    }
}

/// The part of Settings that is about new versions.
struct UpdateSettings: View {
    @EnvironmentObject private var store: DynoStore
    @State private var answer: String?
    @State private var asking = false

    var body: some View {
        SettingSwitch("Tell me about new versions", isOn: Binding(get: { store.state.preferences.checkForUpdates }, set: { store.state.preferences.checkForUpdates = $0; store.changed() }))
        Text("Once a day Dyno asks GitHub for the number of the newest version. You download and install it yourself; your settings and data stay.")
            .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
        HStack {
            if let version = store.availableUpdate { Button("Get Dyno \(version)…") { store.openUpdatePage() }.buttonStyle(DynoPrimaryButtonStyle()) }
            Button("Check now") { asking = true; Task { answer = await store.checkForUpdate(); asking = false } }.buttonStyle(DynoButtonStyle()).disabled(asking)
            if let answer { Text(answer).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary) }
        }
    }
}
