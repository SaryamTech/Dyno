import DynoCore
import Foundation

@MainActor private final class Heard { var calls: [(name: String, arguments: [String: Any])] = []; var end: String?; var ended = false }

@objcMembers final class ExtensionTests: DynoTestCase {
    nonisolated static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private func probe() throws -> ExtensionPackage { try ExtensionPackage.read(Self.root.appendingPathComponent("Tests/Extensions/probe")) }

    /// Runs a command without any window and waits until it ends or the condition holds.
    @MainActor private func run(_ name: String, limit: Double = 10, address: String = "", until done: @escaping @MainActor (Heard) -> Bool = { $0.ended }) async throws -> (Heard, ExtensionRunner) {
        let package = try probe(), heard = Heard()
        guard let command = package.manifest.commands.first(where: { $0.name == name }) else { throw DynoError("No command \(name)") }
        let runner = ExtensionRunner(package: package, timeLimit: limit)
        runner.ask = { name, arguments, reply in heard.calls.append((name, arguments)); reply(.success(nil)) }
        runner.ended = { heard.end = $0; heard.ended = true }
        runner.start(command, settings: ["word": "given"], arguments: ["city": "Pune", "address": address], appearance: "dark")
        for _ in 0..<600 where !done(heard) { try await Task.sleep(for: .milliseconds(10)) }
        return (heard, runner)
    }

    @MainActor func testWhatExtensionsGetFromThePlatform() async throws {
        try? FileManager.default.removeItem(at: ExtensionStorage.folder("probe"))
        let server = try AnswerServer(#"{"answer":42}"#)
        let (heard, runner) = try await run("platform", address: "http://127.0.0.1:\(try await server.port())")
        server.stop()
        runner.stop()
        XCTAssertTrue(heard.ended && heard.end == nil, heard.end ?? "Did not end")
        let text = ExtensionStorage("probe").values["item:results"] as? String ?? "{}"
        let results = (try JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: String] ?? [:]
        XCTAssertEqual(results.count, 18)
        for (name, result) in results.sorted(by: { $0.key < $1.key }) { XCTAssertEqual(result, "ok", name) }
    }
    @MainActor func testEndlessLoopIsStopped() async throws {
        let began = Date()
        let (heard, runner) = try await run("loop", limit: 0.3)
        runner.stop()
        XCTAssertEqual(heard.end, "The extension was stopped because it did not respond.")
        XCTAssertTrue(Date().timeIntervalSince(began) < 3)
    }
    @MainActor func testErrorsAndMissingFeaturesAreExplained() async throws {
        let broken = try await run("broken") { $0.calls.contains { $0.name == "failed" } }
        broken.1.stop()
        XCTAssertEqual(broken.0.calls.first { $0.name == "failed" }?.arguments["message"] as? String, "On purpose")
        let files = try await run("files")
        files.1.stop()
        XCTAssertEqual(files.0.end, "fs.readFileSync is not available in Dyno.")
        XCTAssertNil(try probe().code(for: "missing"))
        XCTAssertEqual(try probe().manifest.skipped, ["Bar: the “menu-bar” mode is not supported"])
    }
    @MainActor func testDrawingKeepsStateEffectsAndOrder() async throws {
        func tree(_ heard: Heard) -> ExtensionNode? { (heard.calls.last { $0.name == "draw" }?.arguments["tree"] as? [Any])?.first.flatMap(ExtensionNode.init) }
        func titles(_ heard: Heard) -> [String] { tree(heard)?.content.filter { $0.type == "Item" }.map { $0.string("title") } ?? [] }
        func wait(_ heard: Heard, _ done: () -> Bool) async throws { for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) } }
        let (heard, runner) = try await run("drawing") { tree($0) != nil }
        defer { runner.stop() }
        XCTAssertEqual(titles(heard), ["a bright 0", "b bright 0"])
        XCTAssertEqual(tree(heard)?.string("navigationTitle"), "Query , before never")
        runner.invoke(root: 1, function: tree(heard)?.content[1].slot("actions")?.content[0].function("onAction") ?? 0)
        try await wait(heard) { titles(heard).last == "b bright 1" }
        XCTAssertEqual(titles(heard), ["a bright 0", "b bright 1"])
        // State belongs to the key, not to the place in the list.
        runner.invoke(root: 1, function: tree(heard)?.content.last?.content[0].slot("actions")?.content[0].function("onAction") ?? 0)
        try await wait(heard) { titles(heard).first == "b bright 1" }
        XCTAssertEqual(titles(heard), ["b bright 1", "a bright 0"])
        runner.invoke(root: 1, function: tree(heard)?.function("onSearchTextChange") ?? 0, arguments: ["hi"])
        try await wait(heard) { tree(heard)?.string("navigationTitle").contains("HI") == true && tree(heard)?.string("navigationTitle").hasSuffix("before ") == true }
        XCTAssertEqual(tree(heard)?.string("navigationTitle"), "Query HI, before ")
        XCTAssertTrue(heard.calls.filter { $0.name == "draw" }.count < 12, "Draws more often than needed")
    }

    func testDigestCoversEveryCodeFile() throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-extension-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: Self.root.appendingPathComponent("Examples/Extensions/reading-list"), to: copy)
        let first = try ExtensionPackage.read(copy)
        XCTAssertEqual(first.digest, try ExtensionPackage.read(copy).digest)
        let grant = ExtensionGrant(folder: copy.path, digest: first.digest)
        if case .ready = ExtensionLibrary.check(grant) {} else { XCTFail("The same code must run") }
        try Data("exports.read = () => [];".utf8).write(to: copy.appendingPathComponent("links.js"))
        if case .changed = ExtensionLibrary.check(grant) {} else { XCTFail("Changed code must not run") }
        // What a link leads to is outside the folder and is never loaded.
        try FileManager.default.createSymbolicLink(at: copy.appendingPathComponent("hosts.json"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        XCTAssertNil(try ExtensionPackage.read(copy).files["hosts.json"])
    }
    func testStorageHasALimit() throws {
        let storage = ExtensionStorage("limit")
        try storage.set("item:a", "1")
        do { try storage.set("item:b", String(repeating: "x", count: 5_000_001)); XCTFail("No limit") } catch {}
        XCTAssertEqual(ExtensionStorage("limit").values.keys.sorted(), ["item:a"])
    }

    /// The example extension, used through the launcher as a person would.
    @MainActor func testReadingListThroughTheLauncher() async throws {
        try? FileManager.default.removeItem(at: ExtensionStorage.folder("reading-list"))
        let services = LauncherFixture.services()
        let model = services.model
        func wait(_ text: String, _ done: () -> Bool) async throws {
            for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(done(), text)
        }
        let package = try ExtensionPackage.read(Self.root.appendingPathComponent("Examples/Extensions/reading-list"))
        model.willShow()
        services.extensions.askForTrust(package, update: false)
        XCTAssertTrue(services.preferences.extensions.isEmpty && model.confirming != nil, "Trust is asked for first")
        services.preferences.extensionsEnabled = true
        model.confirm()
        try await wait("Commands appear") { services.entry("extension:reading-list:list") != nil }

        model.query = "Add to Reading"
        XCTAssertEqual(model.selectedItem?.title, "Add to Reading List")
        model.performPrimary()
        try await wait("Form") { model.pages.count == 1 && model.pages[0].title == "Reading List" && model.pages[0].form != nil }
        guard let form = model.pages.first?.form else { return }
        XCTAssertEqual(form.fields.map(\.label), ["Title", "Address", "Note"])
        form.change("title", to: "Dyno")
        form.change("address", to: "no address")
        form.send()
        try await wait("The rule of the extension is shown") { form.fields[1].help.contains("full address") }
        form.change("address", to: "https://example.com/dyno")
        form.send()
        try await wait("Saved, and back at the start") { model.pages.isEmpty }
        XCTAssertEqual(model.message, "Saved: Dyno")

        model.query = "Show Reading List"
        model.performPrimary()
        try await wait("List") { model.selectedItem?.title == "Dyno" }
        XCTAssertEqual(model.selectedItem?.subtitle, "example.com")
        XCTAssertEqual(model.currentActions.map(\.title), ["Open in Browser", "Show Details", "Mark as Read", "Remove", "Show: All links", "Show: Unread only"])
        XCTAssertEqual(model.sections.map(\.title), ["Unread"])
        model.perform(model.currentActions[2])
        try await wait("Read") { model.sections.map(\.title) == ["Read"] }
        model.query = "nothing like it"
        XCTAssertEqual(model.empty?.title, "Nothing to read")
        model.query = ""
        model.perform(model.currentActions[1])
        try await wait("Detail") { model.pages.count == 2 && !model.currentActions.isEmpty }
        XCTAssertEqual(model.pages.last?.title, "Dyno")
        XCTAssertEqual(model.currentActions.map(\.title), ["Open in Browser"])
        model.pop()
        XCTAssertEqual(model.selectedItem?.title, "Dyno")
        model.didHide()
        services.extensions.remove(services.preferences.extensions[0])
        XCTAssertFalse(FileManager.default.fileExists(atPath: ExtensionStorage.folder("reading-list").path), "Removing takes its data along")
    }
}
