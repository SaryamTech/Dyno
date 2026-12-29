import Foundation
@testable import DynoCore

@objcMembers final class LibraryTests: DynoTestCase {
    func testImportBringsBackDeletedRecordsAndKeepsNewerOnes() {
        let start = Date(timeIntervalSince1970: 1000)
        var here = Library()
        here.snippets = [Snippet(name: "A", text: "old", keyword: "", modified: start), Snippet(name: "B", text: "b", keyword: "", modified: start)]
        let file = here
        here.snippets[0].text = "new"
        here.snippets[0].modified = start + 50
        here.remove(snippet: here.snippets[1].id, at: start + 60)
        here.add(file, at: start + 100)
        XCTAssertEqual(here.snippets.map(\.text), ["new", "b"])
        XCTAssertTrue(here.deleted.isEmpty)
        XCTAssertEqual(Library.merged([here, here], now: start + 100).snippets.count, 2)
    }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func snippet(_ name: String, _ seconds: TimeInterval, id: UUID = UUID()) -> Snippet { Snippet(id: id, name: name, text: name, keyword: "", modified: start.addingTimeInterval(seconds)) }

    func testMergeKeepsRecordsFromBothSides() {
        var first = Library(), second = Library()
        first.snippets = [snippet("A", 0)]
        second.snippets = [snippet("B", 0)]
        XCTAssertEqual(Library.merged([first, second], now: start).snippets.map(\.name), ["A", "B"])
    }
    func testLatestEditWinsRegardlessOfOrder() {
        let id = UUID()
        var first = Library(), second = Library()
        first.snippets = [snippet("Old", 0, id: id)]
        second.snippets = [snippet("New", 5, id: id)]
        XCTAssertEqual(Library.merged([first, second], now: start).snippets.map(\.name), ["New"])
        XCTAssertEqual(Library.merged([second, first], now: start).snippets.map(\.name), ["New"])
    }
    func testDeletionSpreadsButALaterEditBringsTheRecordBack() {
        let id = UUID()
        var first = Library(), second = Library()
        first.snippets = [snippet("Kept?", 0, id: id)]
        second.snippets = first.snippets
        second.remove(snippet: id, at: start.addingTimeInterval(3))
        XCTAssertEqual(Library.merged([first, second], now: start).snippets.count, 0)
        first.snippets = [snippet("Edited later", 9, id: id)]
        XCTAssertEqual(Library.merged([first, second], now: start).snippets.map(\.name), ["Edited later"])
    }
    func testMergeIsStableAndSameTimeTiesAgreeOnEveryMac() {
        let id = UUID()
        var first = Library(), second = Library()
        first.snippets = [snippet("X", 0, id: id)]
        second.snippets = [snippet("Y", 0, id: id)]
        let one = Library.merged([first, second], now: start), two = Library.merged([second, first], now: start)
        XCTAssertEqual(one, two)
        XCTAssertEqual(Library.merged([one, two], now: start), one)
    }
    func testOldDeletionMarksAreForgotten() {
        var library = Library()
        library.remove(snippet: UUID(), at: start)
        XCTAssertEqual(Library.merged([library], now: start.addingTimeInterval(400 * 86400)).deleted.count, 0)
    }
    func testCommandSettingsMergePerCommand() {
        var first = Library(), second = Library()
        first.configure("app:a", at: start) { $0.alias = "a" }
        second.configure("app:b", at: start) { $0.favourite = true }
        second.configure("app:a", at: start.addingTimeInterval(1)) { $0.alias = "aa" }
        let merged = Library.merged([first, second], now: start)
        XCTAssertEqual(merged.settings(for: "app:a").alias, "aa")
        XCTAssertTrue(merged.settings(for: "app:b").favourite)
    }
    func testOlderAndNewerFilesLoad() throws {
        let old = try JSONDecoder().decode(Library.self, from: Data(#"{"snippets":[{"id":"0B4E0F9C-6E8B-4C57-9C55-7C2D7D1C7A01","name":"Mail","text":"hi"}],"future":true}"#.utf8))
        XCTAssertEqual(old.snippets.first?.name ?? "", "Mail")
        XCTAssertEqual(old.quicklinks.count, 0)
        let library = Library.starter
        XCTAssertEqual(try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library)), library)
        XCTAssertTrue(!library.quicklinks.isEmpty && !library.aiCommands.isEmpty)
    }
}

@objcMembers final class PlaceholderTests: DynoTestCase {
    private var context: PlaceholderText.Context {
        var context = PlaceholderText.Context(now: Date(timeIntervalSince1970: 1_798_538_400), locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
        context.clipboard = "Hello World"; context.selection = "chosen"; context.identifier = { "ID" }
        return context
    }
    private func expand(_ text: String, _ arguments: [String: String] = [:], link: Bool = false) -> String {
        var context = context
        context.arguments = arguments
        return PlaceholderText(text).expanded(context, forLink: link).text
    }
    func testDatesClipboardAndIdentifiers() {
        XCTAssertEqual(expand("{date format=\"yyyy-MM-dd\"}"), "2026-12-29")
        XCTAssertEqual(expand("{date offset=\"+3d\" format=\"yyyy-MM-dd\"}"), "2027-01-01")
        XCTAssertEqual(expand("{date offset=\"-1M +1y\" format=\"yyyy-MM\"}"), "2027-11")
        XCTAssertEqual(expand("{day}"), "Tuesday")
        XCTAssertEqual(expand("{clipboard}/{selection}/{uuid}"), "Hello World/chosen/ID")
    }
    func testModifiers() {
        XCTAssertEqual(expand("{clipboard | uppercase}"), "HELLO WORLD")
        XCTAssertEqual(expand("{clipboard | percent-encode}"), "Hello%20World")
        XCTAssertEqual(expand("{clipboard | lowercase | trim}"), "hello world")
    }
    func testUnknownBracesStayAsTyped() {
        XCTAssertEqual(expand("func a() { return {b} } {"), "func a() { return {b} } {")
    }
    func testClipboardContentIsNotExpandedAgain() {
        var context = context
        context.clipboard = "{date}"
        XCTAssertEqual(PlaceholderText("{clipboard}").expanded(context).text, "{date}")
    }
    func testArgumentsAreListedOnceAndHaveDefaults() {
        let text = PlaceholderText("Dear {argument name=\"Name\"}, {argument name=\"Name\"} {argument} {argument name=\"City\" default=\"Chennai\"}")
        XCTAssertEqual(text.arguments.map(\.name), ["Name", "Argument", "City"])
        XCTAssertEqual(expand("{argument name=\"City\" default=\"Chennai\"}"), "Chennai")
        XCTAssertEqual(expand("{argument name=\"City\" default=\"Chennai\"}", ["City": "Pune"]), "Pune")
    }
    func testLinksEncodeWhatTheUserTyped() {
        XCTAssertEqual(expand("https://example.com/?q={query}", ["Query": "a b&c"], link: true), "https://example.com/?q=a%20b%26c")
        XCTAssertEqual(expand("{query | raw}", ["Query": "https://a.b/c d"], link: true), "https://a.b/c d")
    }
    func testCursorPositionCountsVisibleCharacters() {
        let result = PlaceholderText("<b>{cursor}</b>👍🏽").expanded(context)
        XCTAssertEqual(result.text, "<b></b>👍🏽")
        XCTAssertEqual(result.charactersAfterCursor, 5)
        XCTAssertNil(PlaceholderText("plain").expanded(context).charactersAfterCursor)
    }
}

@objcMembers final class SnippetTriggerTests: DynoTestCase {
    private let mail = UUID(), sign = UUID()
    private func trigger() -> SnippetTrigger { SnippetTrigger(keywords: [";mail": mail, "sig": sign]) }
    private func type(_ text: String, into trigger: inout SnippetTrigger) -> SnippetTrigger.Match? {
        var match: SnippetTrigger.Match?
        for character in text { match = trigger.type(String(character)) ?? match }
        return match
    }
    func testKeywordWithPunctuationFiresAtOnce() {
        var trigger = trigger()
        XCTAssertEqual(type("hello ;mail", into: &trigger), .init(id: mail, deleteCount: 5, delimiter: ""))
    }
    func testPlainWordWaitsForTheEndOfTheWord() {
        var trigger = trigger()
        XCTAssertNil(type("sig", into: &trigger))
        XCTAssertEqual(trigger.type(" "), .init(id: sign, deleteCount: 4, delimiter: " "))
        XCTAssertNil(type("signal ", into: &trigger))
        XCTAssertNil(type("desig ", into: &trigger))
    }
    func testBackspaceAndResetAreFollowed() {
        var trigger = trigger()
        _ = type(";maik", into: &trigger); trigger.backspace()
        XCTAssertNotNil(trigger.type("l"))
        _ = type(";mai", into: &trigger); trigger.reset()
        XCTAssertNil(trigger.type("l"))
    }
    func testOnlyAFewCharactersAreEverHeld() {
        var trigger = trigger()
        _ = type(String(repeating: "secret words ", count: 50), into: &trigger)
        XCTAssertTrue(trigger.heldCharacterCount <= 7)
        XCTAssertEqual(SnippetTrigger(keywords: [:]).heldCharacterCount, 0)
    }
}
