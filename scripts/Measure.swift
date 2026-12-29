import AppKit
import DynoCore
import SwiftUI

/// Times the real windows with made-up content. Usage: Measure [launcher] [emoji] [pictures] [texts] [files] [island] [dashboard] [frames]. Without a name, all of them.
/// Windows appear for a few seconds at a time. The part about frames needs an awake display that nobody is using, and stops when someone does.
@main struct Measure {
    static let words = ["calendar", "system settings", "terminal", "lock screen", "left half", "120 usd in inr", "5 km in miles", "zzzz"]
    static let clock = ContinuousClock()

    @MainActor static func main() async throws {
        // It writes and clears Dyno's data, so it needs a folder of its own.
        guard DynoFolders.override != nil else { print("Run this with scripts/measure.sh."); exit(2) }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let chosen = Set(CommandLine.arguments.dropFirst())
        func wanted(_ name: String) -> Bool { chosen.isEmpty || chosen.contains(name) }
        print("Display \(CGDisplayIsAsleep(CGMainDisplayID()) != 0 ? "asleep" : "awake")")
        if wanted("pictures") { try Samples.writePictures() }
        let store = DynoStore(preview: true)
        store.state.preferences.onboardingComplete = true
        store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version
        store.state.preferences.launcher.shortcutEnabled = false
        store.state.preferences.launcher.clipboardEnabled = true
        let services = LauncherServices(store: store)
        services.library.edit { library in
            library.snippets = (1...100).map { Snippet(name: "Snippet \($0)", text: "Text number \($0)", keyword: ";s\($0)") }
        }
        services.apps.refresh()
        services.prepare()
        for _ in 0..<500 where services.apps.apps.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        if wanted("launcher") { try await launcher(services) }
        if wanted("emoji") { try await emoji(services) }
        if wanted("pictures") { try await pictures(services) }
        if wanted("texts") { try await texts(store) }
        if wanted("files") { try await files() }
        if wanted("island") || wanted("dashboard") || wanted("frames") {
            // The window the app itself uses, opened and closed the way the menu-bar icon does it.
            let island = IslandController(store: store, launcher: services)
            island.start()
            if wanted("island") { try await opening(island, store) }
            if wanted("dashboard") { try await dashboard(island, store) }
            if wanted("frames") { try await frames(island, services, store) }
            island.close()
        }
        exit(0)
    }

    // MARK: Launcher

    /// What the keyboard shortcut calls, until the frame has been handed to the window server.
    @MainActor private static func open(_ services: LauncherServices) -> Double { frame(launcherView) { services.toggle() } }
    @MainActor private static var launcherView: NSView {
        guard let view = NSApp.windows.first(where: { $0.title == "Dyno Launcher" })?.contentView else { fatalError("No launcher window") }
        return view
    }

    @MainActor private static func launcher(_ services: LauncherServices) async throws {
        // A long history of use: every entry opened a few times, found with different letters.
        let entries = services.entries()
        for index in 0..<1500 {
            let entry = entries[index * 7 % entries.count].item
            services.library.recordUse(entry.id, query: String(entry.title.prefix(1 + index % 5)).lowercased() + (index % 3 == 0 ? "\(index % 180)" : ""))
        }
        print("\(entries.count) entries, \(services.apps.apps.count) of them apps, \(services.library.usage.itemCount) with a usage history")
        report("First opening", [open(services)])
        services.controller.hide()
        // Closing fades for a quarter of a second and clears up afterwards. Opening again before that has the clearing up to do.
        for (name, wait) in [("Opening again after half a second", 500), ("Opening again after 30 ms", 30)] {
            var openings: [Double] = []
            for _ in 0..<120 {
                try await pause(wait)
                openings.append(open(services))
                guard services.controller.isVisible else { fatalError("The launcher did not open") }
                try await pause(30)
                services.controller.hide()
            }
            report(name, openings)
        }

        var typing: [Double] = []
        for _ in 0..<3 {
            for word in words {
                services.controller.show()
                try await pause(15)
                for length in 1...word.count {
                    typing.append(frame(launcherView) { services.model.query = String(word.prefix(length)) })
                    try await pause(15)
                }
                services.controller.hide()
            }
        }
        report("Finding and drawing results for a letter", typing)
        // On its own and afterwards, so that nothing is prepared for the drawing above.
        let source = RootSource(services: services)
        report("Finding them, without drawing", (words + words).flatMap { word in (1...word.count).map { length in time { _ = source.sections(for: String(word.prefix(length))) } } })
    }

    @MainActor private static func emoji(_ services: LauncherServices) async throws {
        services.controller.show()
        try await pause(2000)
        report("Emoji, first opening", [frame(launcherView) { services.model.open(.emoji) }])
        var opening: [Double] = [], typing: [Double] = []
        for _ in 0..<100 {
            services.model.open(.all)
            try await pause(30)
            opening.append(frame(launcherView) { services.model.open(.emoji) })
            try await pause(30)
        }
        report("Emoji, opening", opening)
        for _ in 0..<3 {
            for word in ["heart", "arrow right", "smile", "flag india", "tick", "zzzz"] {
                for length in 1...word.count {
                    typing.append(frame(launcherView) { services.model.query = String(word.prefix(length)) })
                    try await pause(15)
                }
                services.model.query = ""
                try await pause(15)
            }
        }
        report("Emoji, finding and drawing", typing)
        services.controller.hide()
    }

    @MainActor private static func pictures(_ services: LauncherServices) async throws {
        services.controller.show()
        try await pause(300)
        let before = footprint()
        report("Clipboard with 30 pictures, first opening", [frame(launcherView) { services.model.open(.clipboard) }])
        print(String(format: "Longest pause of the main thread while the pictures appear: %.1f ms", try await longestPause(during: 1500)))
        var steps: [Double] = []
        for _ in 0..<120 { try await pause(30); steps.append(frame(launcherView) { services.model.move(1) }) }
        report("Clipboard, going through the pictures", steps)
        try await search(services, ["picture", "note 12", "few words"], rounds: 6, "Clipboard with 30 pictures")
        try await pause(500)
        print(String(format: "Memory added by the clipboard page: %.0f MB", footprint() - before))
        services.controller.hide()

        try await copying("picture of 3024×1964") { $0.setData(Samples.picture(width: 3024, height: 1964, seed: $1 + 100).tiffRepresentation ?? Data(), forType: .tiff) }
        try await copying("picture of 5120×2880") { $0.setData(Samples.picture(width: 5120, height: 2880, seed: $1 + 100).tiffRepresentation ?? Data(), forType: .tiff) }
    }

    /// Types the words letter by letter. A letter blocks the main thread for one time, and its results are drawn after another.
    @MainActor private static func search(_ services: LauncherServices, _ words: [String], rounds: Int, _ name: String) async throws {
        var blocked: [Double] = [], answered: [Double] = []
        for _ in 0..<rounds {
            for word in words {
                for length in 1...word.count {
                    try await pause(30)
                    let start = clock.now
                    var longest = frame(launcherView) { services.model.query = String(word.prefix(length)) }
                    while services.model.source?.awaitsResults == true {
                        let before = clock.now
                        try await pause(1)
                        longest = max(longest, milliseconds(clock.now - before) - 1)
                    }
                    // The rows have arrived. SwiftUI may have drawn them during the last pause already.
                    longest = max(longest, frame(launcherView) {})
                    blocked.append(longest)
                    answered.append(milliseconds(clock.now - start))
                }
            }
        }
        report("\(name), letter to drawn results", answered)
        report("\(name), main thread blocked by a letter", blocked)
    }
    /// Puts something on a clipboard of its own and has a history record it.
    @MainActor private static func copying(_ name: String, _ write: (NSPasteboard, Int) -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-measure-\(UUID().uuidString)")
        let board = NSPasteboard(name: .init("dyno-measure"))
        defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: folder) }
        let history = ClipboardHistory(folder: folder, board: board)
        var preferences = LauncherPreferences()
        preferences.clipboardEnabled = true
        preferences.clipboardPolicy.maxBytes = 50_000_000
        history.apply(preferences)
        var blocked: [Double] = []
        for seed in 0..<12 {
            board.clearContents()
            write(board, seed)
            blocked.append(max(time { history.check() }, try await longestPause(during: 900)))
        }
        report("Copying a \(name), main thread blocked", blocked)
        history.clear()
    }

    /// Two hundred long texts in the history.
    @MainActor private static func texts(_ store: DynoStore) async throws {
        for (count, kilobytes) in [(200, 5), (200, 50), (1000, 1)] {
            try Samples.writeTexts(count, kilobytes: kilobytes)
            store.state.preferences.launcher.clipboardPolicy.maxItems = count
            let services = LauncherServices(store: store)
            services.apply()
            services.controller.show(.clipboard)
            try await pause(500)
            try await search(services, ["lantern", "copper 7", "zzzz"], rounds: 6, "Clipboard with \(count) texts of \(kilobytes) KB")
            services.controller.hide()
            try await pause(400)
            NSApp.windows.filter { $0.title == "Dyno Launcher" }.forEach { $0.title = "Done" }
        }
        try await copying("plain text of 5 MB") { $0.setString(Samples.text(5000, seed: $1), forType: .string) }
        try await copying("text of 5 MB with accents and emoji") { $0.setString(String(repeating: "é🙂 ñandú \($1) ", count: 5_000_000 / 22), forType: .string) }
    }

    // MARK: Files

    @MainActor private static func files() async throws {
        report("Files opened before, read once when the page opens, on another thread", (0..<3).map { _ in time { _ = FileSearch.openedFiles().run() } })
        for word in ["rea", "readme", "budget", "index", "a b"] { report("Files named “\(word)”, one search on another thread", (0..<3).map { _ in time { _ = FileSearch.spotlight(word).run() } }) }
        // New words each time: Spotlight answers a repeated question faster.
        for (gap, words) in [(100, ["invoice", "contract", "holiday", "summary"]), (150, ["licence", "budget", "schema", "letter"]), (200, ["package", "report", "ticket", "manual"])] {
            var waits: [Double] = []
            for word in words {
                let search = FileSearch()
                for length in 1...word.count {
                    search.search(String(word.prefix(length)))
                    if length < word.count { try await pause(gap) }
                }
                let start = clock.now
                while search.isSearching, clock.now - start < .seconds(20) { try await pause(5) }
                waits.append(milliseconds(clock.now - start))
                try await pause(1500)
            }
            report("Files typed with \(gap) ms between letters, last letter to results", waits)
        }
    }

    // MARK: Island

    @MainActor private static func opening(_ island: IslandController, _ store: DynoStore) async throws {
        try await pause(500)
        let preparing = Task { await store.prepare() }
        print(String(format: "Preparing the island once after the start: main thread blocked %.1f ms", try await longestPause(during: 400)))
        await preparing.value
        guard let view = island.panel.contentView else { return }
        var first: [Double] = [], longest: [Double] = [], figures: [Double] = [], start: [Double] = [], closing: [Double] = []
        for round in 0..<101 {
            let value = frame(view) { island.toggle() }
            guard store.expanded else { fatalError("The island did not open") }
            let moving = try await longestPause(during: Int(IslandMotion.duration * 1000)), after = try await longestPause(during: 300)
            if round == 0 { report("Island, very first opening until its first picture", [value]) } else { first.append(value); longest.append(moving); figures.append(after) }
            // The window shrinks 0.1 s after the shape has come to rest. That belongs to closing too.
            let shrinking = frame(view) { island.toggle() }, rest = try await longestPause(during: 650)
            if round > 0 { start.append(shrinking); closing.append(max(shrinking, rest)) }
            guard island.panel.frame.height < 100 else { fatalError("The window did not shrink") }
        }
        report("Island, opening until its first picture", first)
        report("Island, longest pause while it grows", longest)
        report("Island, longest pause just after, when the first figures arrive", figures)
        report("Island, closing until its first picture", start)
        report("Island, longest pause while it closes, with the last resize", closing)
    }

    @MainActor private static func dashboard(_ island: IslandController, _ store: DynoStore) async throws {
        island.show(.overview)
        // The same once-a-second clock as in the app.
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { store.tick(Date()) } }
        RunLoop.main.add(timer, forMode: .common)
        try await pause(3000)
        let before = processorSeconds(), start = clock.now
        try await pause(20000)
        print(String(format: "Open dashboard: %.2f%% of one core over 20 s, %.0f MB", (processorSeconds() - before) / (milliseconds(clock.now - start) / 1000) * 100, footprint()))
        timer.invalidate()
        island.collapse()
    }

    // MARK: Frames

    /// Opens and closes both windows without forcing anything to be drawn, and watches the screen's refreshes meanwhile.
    @MainActor private static func frames(_ island: IslandController, _ services: LauncherServices, _ store: DynoStore) async throws {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0, let view = island.panel.contentView, let screen = island.panel.screen else { print("Frames: needs an awake display"); return }
        print("Screen refreshes at most \(screen.maximumFramesPerSecond) times a second, reduced motion \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "on" : "off")")
        let period = IslandMotion.duration + 0.15
        await store.prepare()
        try await pause(500)
        var opening = FrameWatch(), closing = FrameWatch()
        for _ in 0..<40 {
            guard nobodyIsHere else { print("Stopped: someone is using the Mac"); return }
            try await opening.watch(view, for: period) { island.toggle() }
            guard store.expanded else { fatalError("The island did not open") }
            try await pause(400)
            try await closing.watch(view, for: period) { island.toggle() }
            try await pause(250)
        }
        opening.report("Island opening")
        closing.report("Island closing")
        var showing = FrameWatch(), hiding = FrameWatch()
        for _ in 0..<40 {
            guard nobodyIsHere else { print("Stopped: someone is using the Mac"); return }
            try await showing.watch(view, for: 0.3) { services.toggle() }
            guard services.controller.isVisible else { fatalError("The launcher did not open") }
            try await pause(200)
            try await hiding.watch(view, for: 0.4) { services.controller.hide() }
            try await pause(200)
        }
        showing.report("Launcher opening")
        hiding.report("Launcher closing")
    }
    private static let started = clock.now
    /// No key press and no movement of the pointer since the start.
    private static var nobodyIsHere: Bool {
        guard let any = CGEventType(rawValue: ~0) else { return false }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any) > milliseconds(clock.now - started) / 1000
    }

    // MARK: Measuring

    /// Runs the change, then draws it and hands the frame to the window server.
    @MainActor private static func frame(_ view: NSView, _ change: () -> Void) -> Double {
        time {
            change()
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            CATransaction.flush()
        }
    }
    private static func time(_ work: () -> Void) -> Double { milliseconds(clock.measure(work)) }
    private static func milliseconds(_ duration: Duration) -> Double { Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15 }
    private static func pause(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }
    /// How long the main thread was kept from other work at worst.
    @MainActor private static func longestPause(during period: Int) async throws -> Double {
        let end = clock.now + .milliseconds(period)
        var last = clock.now, longest = 0.0
        while last < end {
            try await pause(1)
            let now = clock.now
            longest = max(longest, milliseconds(now - last) - 1)
            last = now
        }
        return longest
    }
    private static func report(_ name: String, _ values: [Double]) {
        let sorted = values.sorted()
        if sorted.count == 1 { print(String(format: "%@: %.1f ms", name, sorted[0])); return }
        // With few runs the 95% value is only the slowest one under another name.
        let most = sorted.count < 100 ? "" : String(format: "95%% within %.1f ms, ", sorted[sorted.count * 95 / 100])
        print(String(format: "%@: median %.1f ms, %@slowest %.1f ms (%d runs)", name, sorted[sorted.count / 2], most, sorted[sorted.count - 1], sorted.count))
    }
    private static func processorSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ value: timeval) -> Double { Double(value.tv_sec) + Double(value.tv_usec) / 1e6 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }
    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }
}

/// The refreshes of the screen that the main thread was in time for.
@MainActor private struct FrameWatch {
    @MainActor private final class Refreshes: NSObject {
        var times: [CFTimeInterval] = []
        @objc func refresh(_ link: CADisplayLink) { times.append(link.timestamp) }
    }
    private var gaps: [Double] = [], longest: [Double] = [], missed = 0, interval = 0.0

    mutating func watch(_ view: NSView, for seconds: Double, _ change: () -> Void) async throws {
        let refreshes = Refreshes()
        let link = view.displayLink(target: refreshes, selector: #selector(Refreshes.refresh))
        let rate = Float(view.window?.screen?.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        try await Task.sleep(for: .milliseconds(60)) // The link needs a moment to start.
        let before = max(0, refreshes.times.count - 1)
        change()
        try await Task.sleep(for: .seconds(seconds))
        link.invalidate()
        interval = 1000 / Double(rate)
        let times = refreshes.times[before...]
        let run = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }
        gaps += run
        longest.append(run.max() ?? 0)
        missed += run.reduce(0) { $0 + max(0, Int(($1 / interval).rounded()) - 1) }
    }
    func report(_ name: String) {
        let sorted = gaps.sorted(), worst = longest.sorted()
        guard let slowest = sorted.last else { return }
        print(String(format: "%@: from frame to frame median %.1f ms, 95%% within %.1f ms, slowest %.1f ms; %d of %d refreshes missed (%.1f%%); longest gap of a run, median %.1f ms (%d runs)",
                     name, sorted[sorted.count / 2], sorted[sorted.count * 95 / 100], slowest, missed, gaps.count + missed, Double(missed) / Double(gaps.count + missed) * 100, worst[worst.count / 2], longest.count))
    }
}

private enum Samples {
    /// A made-up screen picture: coloured blocks, some of them noisy like a photo.
    static func picture(width: Int, height: Int, seed: Int) -> NSBitmapImageRep {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32), let bytes = bitmap.bitmapData else { fatalError("No bitmap") }
        var state = UInt32(truncatingIfNeeded: seed &* 2654435761 | 1)
        for y in 0..<height {
            for x in 0..<width {
                state ^= state << 13; state ^= state >> 17; state ^= state << 5
                let block = (x / 160 &* 73 &+ y / 120 &* 151 &+ seed &* 37) & 255, noisy = block % 3 == 0, offset = (y * width + x) * 4
                bytes[offset] = UInt8(noisy ? (block &+ Int(state & 15)) & 255 : block)
                bytes[offset + 1] = UInt8((block &* 2) & 255)
                bytes[offset + 2] = UInt8(255 - block)
                bytes[offset + 3] = 255
            }
        }
        return bitmap
    }
    /// Made-up prose, different for every seed.
    static func text(_ kilobytes: Int, seed: Int) -> String {
        let words = ["river", "lantern", "paper", "window", "copper", "garden", "signal", "winter", "harbour", "engine", "velvet", "market"]
        var state = UInt32(truncatingIfNeeded: seed &* 2654435761 | 1), text = "Text \(seed)\n"
        text.reserveCapacity(kilobytes * 1024 + 20)
        while text.utf8.count < kilobytes * 1024 {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            text += words[Int(state % 12)] + (state % 17 == 0 ? ".\n" : " ")
        }
        return text
    }
    static func writeTexts(_ count: Int, kilobytes: Int) throws {
        var timeline = ClipboardTimeline()
        for index in 0..<count { timeline.insert(ClipboardEntry(kind: .text, text: text(kilobytes, seed: index + 1), digest: "\(index)", bytes: kilobytes * 1024, source: nil, at: Date().addingTimeInterval(Double(index - count) * 60))) }
        try DynoFolders.writePrivate(JSONEncoder().encode(timeline), to: DynoFolders.support.appendingPathComponent("Clipboard/history.json"))
    }
    /// Thirty pictures and thirty texts in the clipboard folder, before the history is loaded.
    static func writePictures() throws {
        let folder = DynoFolders.support.appendingPathComponent("Clipboard", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Images"), withIntermediateDirectories: true)
        var timeline = ClipboardTimeline()
        for index in 0..<30 {
            guard let data = picture(width: 2560, height: 1600, seed: index).representation(using: .png, properties: [:]) else { continue }
            let at = Date().addingTimeInterval(Double(index - 60) * 60)
            timeline.insert(ClipboardEntry(kind: .text, text: "Note \(index) with a few words", digest: "text\(index)", bytes: 24, source: nil, at: at.addingTimeInterval(-7200)))
            let entry = ClipboardEntry(kind: .image, text: "", digest: "image\(index)", bytes: data.count, source: nil, at: at)
            timeline.insert(entry)
            try data.write(to: folder.appendingPathComponent("Images/\(entry.id.uuidString).png"))
        }
        try JSONEncoder().encode(timeline).write(to: folder.appendingPathComponent("history.json"))
    }
}
