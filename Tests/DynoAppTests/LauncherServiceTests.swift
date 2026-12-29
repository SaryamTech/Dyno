import AppKit
import DynoCore
import Network

@objcMembers final class LauncherServiceTests: DynoTestCase {
    private func temporaryFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Off the main thread

    @MainActor func testAnAppThatDoesNotAnswerHoldsBackOnlyItsOwnWindows() async throws {
        var steps: [[String]] = [], longest = 0.0
        let watcher = Task { @MainActor in
            var last = CACurrentMediaTime()
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)); let now = CACurrentMediaTime(); longest = max(longest, now - last); last = now }
        }
        let start = CACurrentMediaTime()
        var first: Double?
        let all = await WindowManager.gather(from: ["hangs", "a", "b"], read: { app in
            if app == "hangs" { Thread.sleep(forTimeInterval: 0.5) }
            return ["\(app) 1", "\(app) 2"]
        }) { steps.append($0); if first == nil { first = CACurrentMediaTime() - start } }
        watcher.cancel()
        XCTAssertEqual(all, ["hangs 1", "hangs 2", "a 1", "a 2", "b 1", "b 2"])
        XCTAssertEqual(steps.count, 3)
        XCTAssertEqual(steps[1], ["a 1", "a 2", "b 1", "b 2"])
        XCTAssertTrue((first ?? 1) < 0.3)
        XCTAssertTrue(longest < 0.2, "The main thread kept going")
    }
    @MainActor func testThrottleRunsTheFirstAndTheLastCall() async throws {
        let throttle = Throttle(.milliseconds(40))
        var seen: [Int] = []
        for value in 1...5 { throttle { seen.append(value) } }
        XCTAssertEqual(seen, [1])
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(seen, [1, 5])
        throttle { seen.append(6) }
        throttle { seen.append(7) }
        throttle.flush()
        XCTAssertEqual(seen, [1, 5, 6, 7], "Nothing is lost at the end")
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(seen, [1, 5, 6, 7])
    }
    @MainActor func testSyncStatusTellsItsObservers() async throws {
        let folder = temporaryFolder(), sync = SyncService()
        defer { try? FileManager.default.removeItem(at: folder) }
        var states: [SyncService.State] = []
        let watch = sync.$state.sink { states.append($0) }
        _ = await sync.run(Library(), folder: folder, identity: "one")
        _ = await sync.run(Library(), folder: folder.appendingPathComponent("missing"), identity: "one")
        watch.cancel()
        XCTAssertEqual(states.count, 5)
        XCTAssertEqual(states[1], .working)
        if case .done(_, let others) = states[2] { XCTAssertEqual(others, 0) } else { XCTFail("Not done") }
        if case .failed = states[4] {} else { XCTFail("Not failed") }
    }

    // MARK: Clipboard

    @MainActor func testClipboardHistoryRecordsOnlyWhatItMay() async throws {
        let board = NSPasteboard(name: .init("dyno-test-\(UUID().uuidString)")), folder = temporaryFolder().appendingPathComponent("Clipboard")
        defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        var own = -1
        let history = ClipboardHistory(folder: folder, board: board) { own }
        func copy(_ text: String, _ mark: String? = nil) {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            if let mark { item.setString("", forType: .init(mark)) }
            board.writeObjects([item])
        }
        copy("before")
        var preferences = LauncherPreferences()
        history.apply(preferences)
        XCTAssertTrue(history.timeline.entries.isEmpty, "Off until it is turned on")
        preferences.clipboardEnabled = true
        preferences.clipboardPolicy.excludedApps = []
        history.apply(preferences)
        history.check()
        XCTAssertTrue(history.timeline.entries.isEmpty, "Copied before it was turned on")
        copy("one"); history.check()
        copy("secret", "org.nspasteboard.ConcealedType"); history.check()
        copy("passing", "org.nspasteboard.TransientType"); history.check()
        copy("mine"); own = board.changeCount; history.check()
        copy("https://example.com"); history.check()
        await history.settled()
        XCTAssertEqual(history.timeline.entries.map(\.text), ["https://example.com", "one"])
        XCTAssertEqual(history.timeline.entries[0].kind, .link)

        let picture = NSImage(size: CGSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        board.clearContents()
        board.writeObjects([picture])
        history.check()
        copy("after the picture"); history.check()
        await history.settled()
        XCTAssertEqual(history.timeline.entries.map(\.kind), [.text, .image, .link, .text], "In the order they were copied")
        let entry = history.timeline.entries[1]
        guard let file = history.pictureFile(entry) else { XCTFail("No file"); return }
        let small = await PictureCache.shared.load(file, pixels: 2)
        XCTAssertEqual(small?.size.width, 2)
        try history.copy(entry)
        XCTAssertNotNil(board.data(forType: .png))
        history.saveNow()
        let permissions = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("history.json").path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
        XCTAssertEqual(ClipboardHistory(folder: folder, board: board).timeline.entries.count, 4)

        // A file that belongs to no entry is left over from a crash.
        let orphan = file.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).png")
        try Data([1]).write(to: orphan)
        await ClipboardHistory(folder: folder, board: board).settled()
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        // A copy that is still being written must not survive clearing.
        copy("too late"); history.check()
        history.apply(LauncherPreferences())
        history.clear()
        await history.settled()
        XCTAssertTrue(history.timeline.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "Clearing removes the files")
        XCTAssertTrue(ClipboardHistory(folder: folder, board: board).timeline.entries.isEmpty)
    }

    // MARK: Library and sync

    @MainActor private func clipboardPage(_ texts: [String], pinned: Set<String> = [], ago: (Int) -> TimeInterval = { Double($0) * 60 }) throws -> LauncherServices {
        var timeline = ClipboardTimeline()
        for (index, text) in texts.enumerated().reversed() {
            let entry = ClipboardEntry(kind: ClipboardEntry.kind(ofText: text), text: text, digest: text, bytes: text.utf8.count, source: nil, at: Date().addingTimeInterval(-ago(index)))
            timeline.insert(entry)
            if pinned.contains(text) { timeline.togglePin(entry.id) }
        }
        _ = LauncherFixture.services()
        try DynoFolders.writePrivate(JSONEncoder().encode(timeline), to: DynoFolders.support.appendingPathComponent("Clipboard/history.json"))
        let store = DynoStore(preview: true)
        store.state.preferences.onboardingComplete = true
        store.state.preferences.launcher.shortcutEnabled = false
        store.state.preferences.launcher.clipboardEnabled = true
        let services = LauncherServices(store: store)
        services.model.willShow()
        services.model.open(.clipboard)
        return services
    }
    @MainActor private func answered(_ model: LauncherModel) async throws {
        for _ in 0..<500 where model.source?.awaitsResults == true { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertFalse(model.source?.awaitsResults ?? true)
    }
    @MainActor func testClipboardSearchRunsAsideAndSelectsTheBestRow() async throws {
        let services = try clipboardPage(["pear", "apple pie", "grape", "apple juice"]), model = services.model
        defer { model.didHide(); services.clipboard.clear() }
        XCTAssertEqual(model.sections.flatMap(\.items).map(\.title), ["pear", "apple pie", "grape", "apple juice"])
        let before = model.sections.flatMap(\.items).count
        model.query = "app"
        XCTAssertEqual(model.sections.flatMap(\.items).count, before, "The old rows stay until the answer is there")
        try await answered(model)
        XCTAssertEqual(model.sections.flatMap(\.items).map(\.title), ["apple pie", "apple juice"])
        XCTAssertEqual(model.selectedItem?.title, "apple pie")
        // Quick typing: only the last question is answered.
        for text in ["g", "gr", "gra", "p", "pe", "pea"] { model.query = text }
        try await answered(model)
        XCTAssertEqual(model.sections.flatMap(\.items).map(\.title), ["pear"])
        model.query = "nothing like it"
        try await answered(model)
        XCTAssertEqual(model.empty?.title, "Nothing found")
        model.query = ""
        XCTAssertEqual(model.sections.flatMap(\.items).count, 4)
    }
    /// Return right after the last letter must not paste a row that is about to go.
    @MainActor func testKeysWaitForTheRowsTheyAreMeantFor() async throws {
        let services = try clipboardPage(["pear", "apple pie", "grape", "apple juice"]), model = services.model
        defer { model.didHide(); services.clipboard.clear() }
        model.query = "app"
        for key in [Key.down, Key.p] {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: key == Key.p ? [.command, .shift] : [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key))
            if let event { XCTAssertTrue(model.handle(event)) }
        }
        XCTAssertTrue(services.clipboard.timeline.entries.allSatisfy { !$0.pinned })
        try await answered(model)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(services.clipboard.timeline.entries.filter(\.pinned).map(\.text), ["apple juice"])
    }
    @MainActor func testClipboardRowsShowTheirTimeAndNoSecondPinnedLabel() throws {
        let services = try clipboardPage(["now", "kept", "old"], pinned: ["kept"]) { [0, 60, 40 * 3600 * 24][$0] / 2 }, model = services.model
        defer { model.didHide(); services.clipboard.clear() }
        XCTAssertEqual(model.sections.map(\.title), ["Pinned", "Today", "Earlier"])
        let rows = model.sections.flatMap(\.items)
        XCTAssertTrue(rows.allSatisfy { $0.marks.isEmpty && !$0.kind.isEmpty })
        XCTAssertEqual(rows[1].kind, services.clipboard.timeline.entries[0].copiedAt.formatted(date: .omitted, time: .shortened))
        XCTAssertEqual(rows[2].kind, services.clipboard.timeline.entries.first { $0.text == "old" }?.copiedAt.formatted(.dateTime.day().month(.abbreviated)))
    }
    @MainActor func testUnreadableLibraryIsKeptAside() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("{ broken".utf8).write(to: folder.appendingPathComponent("library.json"))
        let store = LibraryStore(folder: folder)
        XCTAssertNotNil(store.problem)
        store.edit { $0.snippets.append(Snippet(name: "New", text: "Text", keyword: "")) }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        guard let kept = names.first(where: { $0.hasPrefix("library-unreadable") }) else { XCTFail("The damaged file is gone"); return }
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(kept), encoding: .utf8), "{ broken")
        XCTAssertTrue(LibraryStore(folder: folder).library.snippets.contains { $0.name == "New" })
    }
    func testTwoMacsMeetInOneFolder() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var first = Library(), second = Library()
        let shared = Snippet(name: "Shared", text: "a", keyword: "")
        first.snippets = [shared]
        second.quicklinks = [Quicklink(name: "Link", link: "https://example.com")]
        first = try SyncService.exchange(first, folder: folder, identity: "one").0
        second = try SyncService.exchange(second, folder: folder, identity: "two").0
        first = try SyncService.exchange(first, folder: folder, identity: "one").0
        XCTAssertEqual(first.snippets.map(\.name), ["Shared"])
        XCTAssertEqual(first.quicklinks.map(\.name), ["Link"])
        XCTAssertEqual(second.snippets.map(\.name), ["Shared"])
        second.remove(snippet: shared.id, at: Date().addingTimeInterval(1))
        _ = try SyncService.exchange(second, folder: folder, identity: "two")
        try Data("still arriving".utf8).write(to: folder.appendingPathComponent("Dyno-three.json"))
        let (last, others) = try SyncService.exchange(first, folder: folder, identity: "one")
        XCTAssertTrue(last.snippets.isEmpty, "Deleting on one Mac deletes on the other")
        XCTAssertEqual(others, 1)
        do { _ = try SyncService.exchange(first, folder: folder.appendingPathComponent("gone"), identity: "one"); XCTFail("A missing folder must be reported") } catch {}
    }

    // MARK: Scripts

    @MainActor func testScriptsAskFirstThenRunAndAskAgainAfterAChange() async throws {
        let folder = temporaryFolder(), services = LauncherFixture.services()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("greet.sh")
        try Data("#!/bin/bash\n# @dyno.title Greet\n# @dyno.mode fullOutput\n# @dyno.argument1 { \"type\": \"text\", \"placeholder\": \"Name\" }\necho \"Hello $1\" > \"$(dirname \"$0\")/out.txt\"\n".utf8).write(to: file)
        try Data("just text".utf8).write(to: folder.appendingPathComponent("readme.txt"))
        services.preferences.scriptsFolder = folder.path
        for _ in 0..<200 where services.scripts.files.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(services.scripts.files.map(\.command.title), ["Greet"])
        let model = services.model, output = folder.appendingPathComponent("out.txt")
        model.willShow()
        model.query = "greet"
        model.performPrimary()
        XCTAssertEqual(model.confirming?.confirmation?.button, "Trust and run")
        model.confirm()
        for _ in 0..<200 where model.pages.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        guard let form = model.pages.first?.form else { XCTFail("No form for the argument"); return }
        form.send()
        XCTAssertEqual(form.problem, "Fill in “Name”.")
        form.change("0", to: "Ana; touch \(folder.path)/injected")
        form.send()
        for _ in 0..<300 where !FileManager.default.fileExists(atPath: output.path) { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "Hello Ana; touch \(folder.path)/injected\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("injected").path), "An argument must not be run as a command")
        services.catalogChanged()
        XCTAssertNil(services.entry("script:\(file.path)")?.item.actions().first?.confirmation)
        try Data("#!/bin/bash\n# @dyno.title Greet\necho changed\n".utf8).write(to: file)
        services.scripts.refresh()
        for _ in 0..<200 where services.scripts.files.first?.command.arguments.isEmpty == false { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(services.entry("script:\(file.path)")?.item.actions().first?.confirmation)
        model.didHide()
    }
    func testProcessRunnerKeepsBothOutputsAndItsTimeLimit() async throws {
        let result = try await ProcessRunner.run("/bin/sh", ["-c", "yes x | head -200000; echo problem >&2; exit 3"])
        XCTAssertEqual(result.output.count, 400_000)
        XCTAssertEqual(result.errors, "problem\n")
        XCTAssertEqual(result.status, 3)
        let began = Date()
        let slow = try await ProcessRunner.run("/bin/sleep", ["20"], timeout: 0.3)
        XCTAssertTrue(slow.status != 0 && Date().timeIntervalSince(began) < 5)
    }

    // MARK: Currency

    @MainActor func testRatesAreFetchedOnceKeptAndReportedWhenMissing() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var requests = 0, status = 500
        let xml = Data("<Cube><Cube time='2026-12-28'><Cube currency='USD' rate='1.25'/><Cube currency='INR' rate='100'/></Cube></Cube>".utf8)
        let service = CurrencyService(folder: folder) { request in requests += 1; return (xml, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!) }
        let now = Date()
        await service.refresh(now: now)
        XCTAssertNil(service.rates)
        XCTAssertNotNil(service.problem)
        status = 200
        await service.refresh(now: now)
        XCTAssertNil(service.problem)
        XCTAssertEqual(Calculator(rates: service.rates).answer("10 usd in inr")?.result.contains("800"), true)
        service.refreshIfNeeded(now: now.addingTimeInterval(3600))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(requests, 2)
        XCTAssertNotNil(CurrencyService(folder: folder) { _ in throw CocoaError(.fileNoSuchFile) }.rates)
    }

    // MARK: Uninstaller

    /// Asks the real Spotlight index. What it finds depends on the Mac, so only the names are checked.
    @MainActor func testTwoLettersShowOpenedFilesWithoutAskingSpotlight() async throws {
        let slow = SlowSearches()
        let search = FileSearch(make: { slow.make($0) }, opened: { .init(run: { ["/a/Report.pdf", "/a/Budget.numbers", "/a/annual report.pdf"] }, stop: {}) })
        var changes = 0
        search.changed = { changes += 1 }
        search.search("re")
        search.prepare()
        for _ in 0..<200 where changes == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(search.paths, ["/a/Report.pdf", "/a/annual report.pdf"], "They appear as soon as they are known")
        XCTAssertFalse(search.isSearching)
        search.search("rep")
        XCTAssertEqual(search.paths, ["/a/Report.pdf", "/a/annual report.pdf"], "At once, before Spotlight answers")
        XCTAssertTrue(search.isSearching)
        for _ in 0..<400 where search.isSearching { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(slow.started, ["rep"])
        XCTAssertEqual(search.paths, ["/tmp/rep", "/a/Report.pdf", "/a/annual report.pdf"], "The whole name, its beginning, a word in it")
        search.search("repo")
        XCTAssertFalse(search.paths.contains("/tmp/rep"), "A name that no longer matches goes at once")
        search.forget("/a/Report.pdf")
        XCTAssertEqual(search.paths, ["/a/annual report.pdf"])
        search.search("")
        XCTAssertTrue(search.paths.isEmpty)
    }
    @MainActor func testFileSearchTakesAnyNumberOfWords() async throws {
        let search = FileSearch()
        for text in ["readme", "read me", "it's \"50%\" *", "   "] {
            search.search(text)
            for _ in 0..<500 where search.isSearching { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertFalse(search.isSearching)
            if text == "readme" { XCTAssertTrue(search.paths.allSatisfy { $0.localizedCaseInsensitiveContains("readme") }) }
            if text == "   " { XCTAssertTrue(search.paths.isEmpty) }
        }
    }
    /// Counts how many searches run at the same moment. Each one takes a second unless it is stopped.
    private final class SlowSearches: @unchecked Sendable {
        private let lock = NSLock()
        private var running = 0
        private(set) var most = 0, started: [String] = []
        func make(_ text: String) -> FileSearch.Job {
            let stop = DispatchSemaphore(value: 0)
            return FileSearch.Job(run: { [self] in
                lock.withLock { running += 1; most = max(most, running); started.append(text) }
                _ = stop.wait(timeout: .now() + 1)
                lock.withLock { running -= 1 }
                return ["/tmp/\(text)"]
            }, stop: { stop.signal() })
        }
    }
    @MainActor func testTypingStopsTheEarlierFileSearch() async throws {
        for gap in [100, 150, 200] {
            let slow = SlowSearches(), search = FileSearch(make: { slow.make($0) })
            for length in 1...6 {
                search.search(String("readme".prefix(length)))
                try await Task.sleep(for: .milliseconds(gap))
            }
            let start = Date()
            for _ in 0..<300 where search.isSearching { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(search.paths, ["/tmp/readme"])
            XCTAssertEqual(slow.most, 1, "Only one search runs at a time")
            XCTAssertTrue(Date().timeIntervalSince(start) < 1.4, "The last search did not wait for the earlier ones")
        }
        let slow = SlowSearches(), search = FileSearch(make: { slow.make($0) })
        search.search("readme")
        try await Task.sleep(for: .milliseconds(300))
        search.cancel()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(search.isSearching)
        XCTAssertTrue(search.paths.isEmpty)
    }
    /// Spotlight needs seconds for some short texts. A stopped search has to end long before that.
    func testAStoppedSpotlightSearchEndsAtOnce() async throws {
        let job = FileSearch.spotlight("erl"), start = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { job.stop() }
        _ = job.run()
        XCTAssertTrue(Date().timeIntervalSince(start) < 0.5)
        let stopped = FileSearch.spotlight("erl"), again = Date()
        stopped.stop()
        XCTAssertTrue(stopped.run().isEmpty)
        XCTAssertTrue(Date().timeIntervalSince(again) < 0.2)
    }
    func testTextInAPictureIsRead() async throws {
        let picture = NSImage(size: NSSize(width: 700, height: 160), flipped: false) { area in
            NSColor.white.setFill()
            area.fill()
            ("Invoice 4711 is due on Friday" as NSString).draw(at: NSPoint(x: 30, y: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black])
            return true
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).tiff")
        defer { try? FileManager.default.removeItem(at: file) }
        try picture.tiffRepresentation?.write(to: file)
        XCTAssertEqual(try await ScreenText.read(file), "Invoice 4711 is due on Friday")
    }
    @MainActor func testUninstallerFindsOnlyFilesOfTheApp() throws {
        let library = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: library) }
        for path in ["Caches/com.example.Sketchy", "Caches/com.example.SketchyPro", "Application Support/Sketchy", "Application Support/Other", "Preferences"] { try FileManager.default.createDirectory(at: library.appendingPathComponent(path), withIntermediateDirectories: true) }
        try Data(count: 5000).write(to: library.appendingPathComponent("Preferences/com.example.Sketchy.plist"))
        let app = InstalledApp(path: library.appendingPathComponent("Sketchy.app").path, name: "Sketchy", bundle: "com.example.Sketchy", search: SearchEntry(title: "Sketchy"))
        let found = UninstallSource.find(app, library: library)
        XCTAssertEqual(found.map(\.url.lastPathComponent).sorted(), ["Sketchy", "Sketchy.app", "com.example.Sketchy", "com.example.Sketchy.plist"])
        XCTAssertTrue(found.reduce(0) { $0 + $1.bytes } >= 5000)
    }

    // MARK: AI

    @MainActor func testAnswersStreamFromALocalServer() async throws {
        let server = try AnswerServer("data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\ndata: [DONE]\n\n")
        defer { server.stop() }
        var settings = ChatSettings()
        let chat = ChatService(), conversation = Conversation()
        chat.send("Hi", in: conversation, settings: settings)
        for _ in 0..<100 where conversation.working { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(conversation.problem, "Choose an AI service in Launcher settings first.")
        settings.service = .local
        settings.addresses = ["local": "http://localhost:\(try await server.port())/v1"]
        settings.models = ["local": "small"]
        chat.retry(conversation, settings: settings)
        for _ in 0..<500 where conversation.working { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(conversation.problem)
        XCTAssertEqual(conversation.messages, [ChatMessage(role: .user, text: "Hi"), ChatMessage(role: .assistant, text: "Hello")])
        XCTAssertTrue(server.received.contains("POST /v1/chat/completions") && server.received.contains("\"model\":\"small\"") && !server.received.contains("Authorization"), server.received)
    }
}

/// Answers every request with the same text.
final class AnswerServer: @unchecked Sendable {
    private let listener: NWListener
    private let lock = NSLock()
    private var text = ""
    var received: String { lock.withLock { text } }
    init(_ body: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            func read() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                    guard let self, let data else { return }
                    let all = self.lock.withLock { self.text += String(decoding: data, as: UTF8.self); return self.text }
                    guard all.contains("\"stream\":true") else { read(); return }
                    connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
            read()
        }
        listener.start(queue: .global())
    }
    func port() async throws -> UInt16 {
        for _ in 0..<200 { if let port = listener.port?.rawValue, port != 0 { return port }; try await Task.sleep(for: .milliseconds(10)) }
        throw CocoaError(.featureUnsupported)
    }
    func stop() { listener.cancel() }
}
