import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import DynoCore

@objcMembers final class UpgradeFeatureTests: DynoTestCase {
    private let utc: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    // MARK: - Smart 20-20-20 Eye Breaks

    func testEyeBreakLifecycleWarningAndCompletion() {
        var engine = EyeBreakEngine()
        let config = EyeBreakConfiguration(enabled: true, intervalMinutes: 5, breakSeconds: 20)
        var t = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertNil(engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc))
        XCTAssertEqual(engine.remainingSeconds, 300)

        // Advance to 8 seconds before break -> warning state.
        for _ in 0..<292 {
            t = t.addingTimeInterval(1)
            XCTAssertNil(engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc))
        }
        XCTAssertTrue(engine.isWarning)
        XCTAssertEqual(Int(engine.remainingSeconds.rounded()), 8)

        // Advance final 8 seconds -> break starts.
        var started = false
        for _ in 0..<8 {
            t = t.addingTimeInterval(1)
            if engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc) == .breakStarted {
                started = true
            }
        }
        XCTAssertTrue(started)
        XCTAssertTrue(engine.isOnBreak)

        // Advance 20s -> break completes and increments completedToday.
        t = t.addingTimeInterval(20)
        XCTAssertEqual(engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc), .breakEnded)
        XCTAssertEqual(engine.completedToday, 1)
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.remainingSeconds, 300)
    }

    func testEyeBreakSmartPausesAndSnoozeSkip() {
        var engine = EyeBreakEngine()
        let config = EyeBreakConfiguration(enabled: true, intervalMinutes: 20, breakSeconds: 20, smartPauseOnCalls: true, smartPauseInFullscreen: true, idleResetSeconds: 60)
        var t = Date(timeIntervalSince1970: 1_700_000_000)

        engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc)
        t = t.addingTimeInterval(10)
        engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: false, calendar: utc)
        XCTAssertEqual(engine.remainingSeconds, 1190)

        // Call active pauses countdown.
        t = t.addingTimeInterval(30)
        engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: false, callActive: true, calendar: utc)
        XCTAssertEqual(engine.state, .paused(reason: .call, remaining: 1190))

        // Fullscreen pauses countdown.
        t = t.addingTimeInterval(30)
        engine.tick(at: t, config: config, idleSeconds: 0, inFullscreen: true, callActive: false, calendar: utc)
        XCTAssertEqual(engine.state, .paused(reason: .fullscreen, remaining: 1190))

        // Idle >= idleResetSeconds resets full work interval cleanly.
        t = t.addingTimeInterval(30)
        engine.tick(at: t, config: config, idleSeconds: 75, inFullscreen: false, callActive: false, calendar: utc)
        XCTAssertEqual(engine.state, .paused(reason: .idle, remaining: 1200))

        // Snooze sets remaining to requested minutes.
        engine.snooze(minutes: 5, at: t, config: config)
        XCTAssertEqual(engine.remainingSeconds, 300)

        // Start break now & skip increments skippedToday.
        engine.startBreakNow(at: t, config: config)
        XCTAssertTrue(engine.isOnBreak)
        engine.skip(at: t, config: config, calendar: utc)
        XCTAssertEqual(engine.skippedToday, 1)
        XCTAssertFalse(engine.isOnBreak)
    }

    func testEyeBreakConfigurationClampsOutOfRangeDecodedValues() throws {
        let raw = Data(#"{"enabled":true,"intervalMinutes":999,"breakSeconds":2,"idleResetSeconds":5}"#.utf8)
        let decoded = try JSONDecoder().decode(EyeBreakConfiguration.self, from: raw)
        XCTAssertTrue(decoded.enabled)
        XCTAssertEqual(decoded.intervalMinutes, 120)
        XCTAssertEqual(decoded.breakSeconds, 10)
        XCTAssertEqual(decoded.idleResetSeconds, 30)
    }

    // MARK: - Natural-Language Task Dates

    func testNaturalTaskParsesTomorrowRelativeWeekdaysAndPlainTitles() {
        // Wednesday, 30 Dec 2026 10:00:00 UTC
        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 10, minute: 0))!

        let tomorrow = NaturalTask.parse("Call Mom tomorrow at 5pm", now: now, calendar: utc)
        XCTAssertEqual(tomorrow.title, "Call Mom")
        XCTAssertEqual(tomorrow.dueAt, utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 17, minute: 0)))

        let relative = NaturalTask.parse("Submit report in 2 hours", now: now, calendar: utc)
        XCTAssertEqual(relative.title, "Submit report")
        XCTAssertEqual(relative.dueAt, now.addingTimeInterval(7200))

        let weekday = NaturalTask.parse("Pay rent friday 10:30am", now: now, calendar: utc)
        XCTAssertEqual(weekday.title, "Pay rent")
        XCTAssertEqual(weekday.dueAt, utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 10, minute: 30)))

        let plain = NaturalTask.parse("Buy oolong tea", now: now, calendar: utc)
        XCTAssertEqual(plain.title, "Buy oolong tea")
        XCTAssertNil(plain.dueAt)

        // Date-only text keeps original as title instead of becoming empty.
        let dateOnly = NaturalTask.parse("tomorrow at noon", now: now, calendar: utc)
        XCTAssertEqual(dateOnly.title, "tomorrow at noon")
        XCTAssertEqual(dateOnly.dueAt, utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12, minute: 0)))
    }

    // MARK: - Smart Plain-English File Filters

    func testSmartFileQueryParsesKindDateAndSizeFilters() {
        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 14, minute: 0))!

        let pdfs = SmartFileQuery.parse("pdfs from last week over 5mb", now: now, calendar: utc)
        XCTAssertTrue(pdfs.hasFilters)
        XCTAssertEqual(pdfs.kind, .pdf)
        XCTAssertEqual(pdfs.minBytes, 5_000_000)
        XCTAssertNotNil(pdfs.modifiedSince)
        XCTAssertTrue(pdfs.nameWords.isEmpty)
        let predicates = pdfs.filterPredicates().joined(separator: " && ")
        XCTAssertTrue(predicates.contains("com.adobe.pdf"))
        XCTAssertTrue(predicates.contains("kMDItemDateAdded"))
        XCTAssertTrue(predicates.contains("kMDItemFSSize >= 5000000"))

        let inDownloads = SmartFileQuery.parse("find all pdfs in downloads from last week", now: now, calendar: utc)
        XCTAssertEqual(inDownloads.kind, .pdf)
        XCTAssertEqual(inDownloads.folder, .downloads)
        XCTAssertNotNil(inDownloads.modifiedSince)
        XCTAssertTrue(inDownloads.nameWords.isEmpty)

        let bigVids = SmartFileQuery.parse("big videos on desktop past 3 days", now: now, calendar: utc)
        XCTAssertEqual(bigVids.kind, .video)
        XCTAssertEqual(bigVids.folder, .desktop)
        XCTAssertEqual(bigVids.minBytes, 10_000_000)
        XCTAssertNotNil(bigVids.modifiedSince)

        let sheets = SmartFileQuery.parse("spreadsheets in documents this month", now: now, calendar: utc)
        XCTAssertEqual(sheets.kind, .spreadsheet)
        XCTAssertEqual(sheets.folder, .documents)

        let slides = SmartFileQuery.parse("powerpoint slides", now: now, calendar: utc)
        XCTAssertEqual(slides.kind, .presentation)
        XCTAssertTrue(slides.nameWords.isEmpty)

        let pitchSlides = SmartFileQuery.parse("pitch slides", now: now, calendar: utc)
        XCTAssertEqual(pitchSlides.kind, .presentation)
        XCTAssertEqual(pitchSlides.nameWords, ["pitch"])

        let wordDocs = SmartFileQuery.parse("word docs from yesterday", now: now, calendar: utc)
        XCTAssertEqual(wordDocs.kind, .document)
        XCTAssertTrue(wordDocs.nameWords.isEmpty)
        XCTAssertNotNil(wordDocs.modifiedSince)
        XCTAssertNotNil(wordDocs.modifiedBefore)
        let yesterdayPred = wordDocs.filterPredicates().joined(separator: " && ")
        XCTAssertTrue(yesterdayPred.contains("kMDItemFSContentChangeDate >=") && yesterdayPred.contains("&& kMDItemFSContentChangeDate <"))
        XCTAssertTrue(yesterdayPred.contains("kMDItemDateAdded >=") && yesterdayPred.contains("&& kMDItemDateAdded <"))

        let recentHour = SmartFileQuery.parse("pdfs last hour", now: now, calendar: utc)
        XCTAssertEqual(recentHour.kind, .pdf)
        XCTAssertEqual(recentHour.modifiedSince, now.addingTimeInterval(-3600))

        let screens = SmartFileQuery.parse("screenshots today", now: now, calendar: utc)
        XCTAssertEqual(screens.kind, .screenshot)
        XCTAssertEqual(screens.modifiedSince, utc.startOfDay(for: now))

        let named = SmartFileQuery.parse("invoice pdf under 2mb", now: now, calendar: utc)
        XCTAssertEqual(named.kind, .pdf)
        XCTAssertEqual(named.maxBytes, 2_000_000)
        XCTAssertEqual(named.nameWords, ["invoice"])

        let plain = SmartFileQuery.parse("from software", now: now, calendar: utc)
        XCTAssertFalse(plain.hasFilters)
        XCTAssertEqual(plain.nameWords, ["from", "software"])
    }

    // MARK: - Offline Developer Micro-Tools

    func testMicroToolsEvaluateOfflineUtilities() {
        let uuid = MicroTools.evaluate("uuid")
        XCTAssertEqual(uuid?.value.count, 36)
        XCTAssertEqual(uuid?.secondaryValue, uuid?.value.uppercased())

        let pass = MicroTools.evaluate("pass 24")
        XCTAssertEqual(pass?.value.count, 24)
        XCTAssertEqual(pass?.secondaryValue?.count, 24)

        let b64Enc = MicroTools.evaluate("b64 hello world")
        XCTAssertEqual(b64Enc?.value, "aGVsbG8gd29ybGQ=")
        let b64Dec = MicroTools.evaluate("b64 aGVsbG8gd29ybGQ=")
        XCTAssertEqual(b64Dec?.value, "hello world")

        let urlEnc = MicroTools.evaluate("urlencode hello world?")
        XCTAssertEqual(urlEnc?.value, "hello%20world%3F")
        let urlDec = MicroTools.evaluate("urldecode hello%20world%3F")
        XCTAssertEqual(urlDec?.value, "hello world?")

        let hash = MicroTools.evaluate("sha256 hello")
        XCTAssertEqual(hash?.value, "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")

        let jsonValid = MicroTools.evaluate(#"json {"b":2,"a":1}"#)
        XCTAssertEqual(jsonValid?.secondaryValue, #"{"a":1,"b":2}"#)
        let jsonRaw = MicroTools.evaluate(#"{"ok":true}"#)
        XCTAssertEqual(jsonRaw?.kind, "JSON")
        let jsonInvalid = MicroTools.evaluate("json {broken}")
        XCTAssertEqual(jsonInvalid?.title, "Invalid JSON")

        let qr = MicroTools.evaluate("qr https://github.com/SaryamTech/Dyno")
        XCTAssertEqual(qr?.isQRCode, true)
        XCTAssertEqual(qr?.value, "https://github.com/SaryamTech/Dyno")

        let count = MicroTools.evaluate("count one two three")
        XCTAssertEqual(count?.value, "3 words · 13 chars · 13 bytes")

        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let epochNow = MicroTools.evaluate("epoch", now: fixedNow)
        XCTAssertEqual(epochNow?.value, "1700000000")
        let epochConv = MicroTools.evaluate("epoch 1700000000")
        XCTAssertTrue(epochConv?.value.hasPrefix("2023-11-14") == true)
    }

    // MARK: - Native Offline PDF, Image & QR Tools

    func testLocalFileToolsImageAndPDFWorkflow() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-tools-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Create two synthetic PNGs (with TIFF metadata attached to the first).
        let img1 = dir.appendingPathComponent("one.png")
        let img2 = dir.appendingPathComponent("two.png")
        try writeSamplePNG(to: img1, width: 200, height: 120, includeMetadata: true)
        try writeSamplePNG(to: img2, width: 160, height: 160, includeMetadata: false)

        let info = try LocalFileTools.imageInfo(at: img1)
        XCTAssertEqual(info.width, 200)
        XCTAssertEqual(info.height, 120)
        XCTAssertTrue(info.hasMetadata)

        let cleaned = try LocalFileTools.stripMetadata(at: img1)
        let cleanInfo = try LocalFileTools.imageInfo(at: cleaned)
        XCTAssertFalse(cleanInfo.hasMetadata)

        let resized = try LocalFileTools.resizeImage(at: img1, maxDimension: 64)
        let resizedInfo = try LocalFileTools.imageInfo(at: resized)
        XCTAssertEqual(max(resizedInfo.width, resizedInfo.height), 64)

        let converted = try LocalFileTools.convertImage(at: img1, to: .jpeg, quality: 0.75)
        XCTAssertEqual(converted.pathExtension, "jpg")
        XCTAssertTrue(LocalFileTools.fileSize(at: converted) > 0)

        let compressed = try LocalFileTools.compressImage(at: img1, quality: 0.6)
        XCTAssertTrue(LocalFileTools.fileSize(at: compressed) > 0)

        // Images -> PDF -> Info -> Split -> Merge -> Compress -> PDF to PNGs.
        let pdfA = dir.appendingPathComponent("a.pdf")
        _ = try LocalFileTools.imagesToPDF([img1, img2], to: pdfA)
        XCTAssertEqual(try LocalFileTools.pdfInfo(at: pdfA).pageCount, 2)

        let split = try LocalFileTools.splitPDF(at: pdfA, fromPage: 2, toPage: 2)
        XCTAssertEqual(try LocalFileTools.pdfInfo(at: split).pageCount, 1)

        let merged = dir.appendingPathComponent("merged.pdf")
        _ = try LocalFileTools.mergePDFs([pdfA, split], to: merged)
        XCTAssertEqual(try LocalFileTools.pdfInfo(at: merged).pageCount, 3)

        let compressedPDF = try LocalFileTools.compressPDF(at: merged)
        XCTAssertEqual(try LocalFileTools.pdfInfo(at: compressedPDF).pageCount, 3)

        let exportedFolder = dir.appendingPathComponent("pages", isDirectory: true)
        let exported = try LocalFileTools.pdfToImages(at: merged, dpi: 72, toFolder: exportedFolder)
        XCTAssertEqual(exported.count, 3)
        XCTAssertEqual(try LocalFileTools.imageInfo(at: exported[0]).width > 0, true)

        // QR code generation
        let qrPNG = LocalFileTools.generateQRCodePNG(for: "https://github.com/SaryamTech/Dyno", dimension: 256)
        XCTAssertNotNil(qrPNG)
        XCTAssertEqual(Array((qrPNG ?? Data()).prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    // MARK: - MCP Protocol & Owner-Only Unix Socket

    func testMCPCatalogAndUnixSocketRoundTrip() throws {
        XCTAssertEqual(MCPCatalog.tools.count, 14)
        XCTAssertEqual(Set(MCPCatalog.tools.map(\.name)).count, 14)

        let sockPath = "/tmp/dyno-core-test-\(UUID().uuidString.prefix(8)).sock"
        let server = MCPSocketServer(path: sockPath) { data in
            let req = try? JSONDecoder().decode(MCPRequest.self, from: data)
            let reply = MCPResponse(id: req?.id, result: .object(["echo": .string(req?.method ?? "")]))
            return (try? JSONEncoder().encode(reply)) ?? Data()
        }
        try server.start()
        defer { server.stop() }

        let perms = (try FileManager.default.attributesOfItem(atPath: sockPath)[.posixPermissions] as? Int) ?? 0
        XCTAssertEqual(perms & 0o777, 0o600, "MCP socket must be owner-only (0600)")

        let payload = try JSONEncoder().encode(MCPRequest(id: .int(7), method: "ping"))
        let replyData = try MCPSocket.send(payload, to: sockPath)
        let reply = try JSONDecoder().decode(MCPResponse.self, from: replyData)
        XCTAssertEqual(reply.id, .int(7))
        XCTAssertEqual(reply.result?["echo"]?.stringValue, "ping")

        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sockPath), "Stopping removes the Unix socket")
    }

    private func writeSamplePNG(to url: URL, width: Int, height: Int, includeMetadata: Bool) throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw LocalFileTools.ToolError.writeFailed("No context")
        }
        ctx.setFillColor(CGColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw LocalFileTools.ToolError.writeFailed("No destination")
        }
        let props: [CFString: Any] = includeMetadata ? [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFSoftware: "DynoTest"]] : [:]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw LocalFileTools.ToolError.writeFailed("Finalize failed") }
    }
}
