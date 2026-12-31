@testable import DynoCore
import Foundation
#if !DYNO_STANDALONE_TESTS
import XCTest
#endif

@objcMembers final class ScriptCommandTests: DynoTestCase {
    func testReadsBothHeaderSpellings() {
        let script = ScriptCommand(source: "#!/usr/bin/env python3\n# @launcher.schemaVersion 1\n# @launcher.title Deploy site\n# @launcher.mode compact\n# @launcher.packageName Work\n# @launcher.needsConfirmation true\n# @launcher.argument1 { \"type\": \"text\", \"placeholder\": \"Branch\", \"optional\": true }\nprint(1)")
        XCTAssertEqual(script?.title, "Deploy site")
        XCTAssertEqual(script?.output, .lastLine)
        XCTAssertEqual(script?.group, "Work")
        XCTAssertEqual(script?.needsConfirmation, true)
        XCTAssertEqual(script?.interpreter, ["/usr/bin/env", "python3"])
        XCTAssertEqual(script?.arguments, [.init(placeholder: "Branch", optional: true, percentEncoded: false, secret: false)])
        XCTAssertEqual(ScriptCommand(source: "// @dyno.title Hello\n// @dyno.mode silent")?.output, ScriptCommand.Output.none)
    }
    func testFilesWithoutTitleAreNotCommands() {
        XCTAssertNil(ScriptCommand(source: "#!/bin/sh\necho hi"))
        XCTAssertNil(ScriptCommand(source: "echo '@dyno.title no'"))
    }
    func testLastLineDropsColoursAndBlankLines() {
        XCTAssertEqual(ScriptCommand.lastLine(of: "one\n\u{1B}[32mdone\u{1B}[0m \n\n"), "done")
        XCTAssertEqual(ScriptCommand.lastLine(of: ""), "")
    }
}

@objcMembers final class MeetingLinkTests: DynoTestCase {
    func testFindsKnownServicesOnly() {
        XCTAssertEqual(MeetingLink.find(in: [nil, "Room 4", "Join: https://acme.zoom.us/j/123?pwd=x thanks"])?.host, "acme.zoom.us")
        XCTAssertNil(MeetingLink.find(in: ["https://example.com", "http://zoom.us/j/1", "https://notzoom.us/j/1"]))
        XCTAssertEqual(MeetingLink.name(of: URL(string: "https://meet.google.com/abc")!), "Google Meet")
    }
}

@objcMembers final class LeftoversTests: DynoTestCase {
    private let app = Leftovers(bundle: "com.acme.Editor", name: "Editor")
    func testMatchesTheAppsOwnFiles() {
        XCTAssertTrue(app.includes("com.acme.Editor.plist", in: "Preferences"))
        XCTAssertTrue(app.includes("com.acme.editor", in: "Containers"))
        XCTAssertTrue(app.includes("com.acme.Editor.savedState", in: "Saved Application State"))
        XCTAssertTrue(app.includes("AB12CD34EF.com.acme.Editor", in: "Group Containers"))
        XCTAssertTrue(app.includes("Editor", in: "Application Support"))
    }
    func testLeavesOtherAppsAlone() {
        XCTAssertFalse(app.includes("com.acme.EditorPro.plist", in: "Preferences"))
        XCTAssertFalse(app.includes("com.acme", in: "Application Support"))
        XCTAssertFalse(app.includes("Editor", in: "Preferences"))
        XCTAssertFalse(app.includes("Editor Notes", in: "Application Support"))
        XCTAssertFalse(Leftovers(bundle: "com.x.Go", name: "Go").includes("Go", in: "Application Support"))
        XCTAssertFalse(Leftovers(bundle: "", name: "Editor").includes("Editor", in: "Application Support"))
    }
    func testProtectsSystemAppsAndDyno() {
        XCTAssertTrue(Leftovers.isProtected(path: "/System/Applications/Mail.app", bundle: "com.apple.mail", own: nil))
        XCTAssertTrue(Leftovers.isProtected(path: "/Applications/Dyno.app", bundle: "com.Saryam.Dyno", own: "com.Saryam.Dyno"))
        XCTAssertFalse(Leftovers.isProtected(path: "/Applications/Editor.app", bundle: "com.acme.Editor", own: "com.Saryam.Dyno"))
    }
}

@objcMembers final class ChatProtocolTests: DynoTestCase {
    private func body(_ request: URLRequest) -> [String: Any] { (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:] }
    func testBuildsAnthropicRequests() throws {
        let request = try ChatProtocol.chat(.anthropic, address: "https://api.anthropic.com/", key: "k", model: "claude-opus-5-5", system: "Be brief", messages: [.init(role: .user, text: "Hi")])
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(body(request)["system"] as? String, "Be brief")
        XCTAssertEqual(body(request)["fallbacks"] as? String, "default")
        XCTAssertNil(body(request)["temperature"])
        let older = try ChatProtocol.chat(.anthropic, address: "https://api.anthropic.com", key: "k", model: "claude-haiku-5-5", system: "", messages: [])
        XCTAssertNil(body(older)["fallbacks"])
    }
    func testBuildsCompatibleRequests() throws {
        let request = try ChatProtocol.chat(.local, address: "http://localhost:11434/v1", key: "", model: "m", system: "S", messages: [.init(role: .user, text: "Hi")])
        XCTAssertEqual(request.url?.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual((body(request)["messages"] as? [[String: String]])?.map { $0["role"] ?? "" }, ["system", "user"])
    }
    func testRefusesPlainHTTPToOtherServers() {
        for address in ["http://example.com/v1", "ftp://localhost", "nonsense", "https://user:pw@example.com"] {
            XCTAssertNil(try? ChatProtocol.models(.openAI, address: address, key: "k"))
        }
        for host in ["localhost", "127.0.0.1", "192.168.1.4", "10.0.0.2", "172.20.1.1", "studio.local", "[::1]"] { XCTAssertTrue(ChatProtocol.isLocal(host)) }
        for host in ["8.8.8.8", "172.32.0.1", "localhost.example.com", "10.example.com"] { XCTAssertFalse(ChatProtocol.isLocal(host)) }
    }
    func testReadsBothReplyStreams() {
        XCTAssertEqual(ChatProtocol.event(from: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel"}}"#), .text("Hel"))
        XCTAssertNil(ChatProtocol.event(from: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}"#))
        XCTAssertNil(ChatProtocol.event(from: "event: message_start"))
        XCTAssertNil(ChatProtocol.event(from: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#))
        XCTAssertEqual(ChatProtocol.event(from: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#), .stopped("The model declined to answer this."))
        XCTAssertEqual(ChatProtocol.event(from: #"data: {"type":"message_stop"}"#), .finished)
        XCTAssertEqual(ChatProtocol.event(from: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#), .failed("Overloaded"))
        XCTAssertEqual(ChatProtocol.event(from: #"data: {"choices":[{"delta":{"content":"lo"},"finish_reason":null}]}"#), .text("lo"))
        XCTAssertEqual(ChatProtocol.event(from: "data: [DONE]"), .finished)
    }
    func testExplainsFailures() {
        XCTAssertEqual(ChatProtocol.failure(status: 401, body: Data(#"{"error":{"message":"invalid x-api-key"}}"#.utf8)), "The API key was not accepted. invalid x-api-key")
        XCTAssertEqual(ChatProtocol.failure(status: 500, body: Data()), "The server answered with error 500.")
        XCTAssertEqual(ChatProtocol.modelNames(from: Data(#"{"data":[{"id":"a"},{"id":"b"}]}"#.utf8)), ["a", "b"])
    }
}

@objcMembers final class SymbolCatalogTests: DynoTestCase {
    func testFindsEmojiByNameAndOwnWords() {
        func top(_ text: String) -> [String] {
            let query = SearchQuery(text)
            return SymbolCatalog.all.compactMap { entry in query.score(entry.search).map { (entry.text, $0) } }.sorted { $0.1 > $1.1 }.prefix(3).map(\.0)
        }
        XCTAssertEqual(top("rocket").first, "🚀")
        XCTAssertEqual(top("flag india").first, "🇮🇳")
        XCTAssertTrue(top("rupee").contains("₹"))
        XCTAssertTrue(top("dyno").contains("🦖"))
        XCTAssertTrue(top("lol").contains("😂"))
    }
    func testCatalogueIsLargeAndUnique() {
        XCTAssertTrue(SymbolCatalog.all.count > 2000)
        XCTAssertEqual(Set(SymbolCatalog.all.map(\.text)).count, SymbolCatalog.all.count)
        XCTAssertFalse(SymbolCatalog.all.contains { $0.name.isEmpty })
    }
}

@objcMembers final class LauncherPreferencesTests: DynoTestCase {
    func testMissingAndDamagedFieldsUseDefaults() throws {
        let read = try JSONDecoder().decode(LauncherPreferences.self, from: Data(#"{"clipboardEnabled":"yes","windowGap":900,"chat":{"service":"carrier pigeon"},"extensionsEnabled":true,"hideClipboardTab":true}"#.utf8))
        XCTAssertEqual(read.shortcut, LauncherPreferences.defaultShortcut)
        XCTAssertFalse(read.clipboardEnabled)
        XCTAssertEqual(read.windowGap, 40)
        XCTAssertNil(read.chat.service)
    }
    private func read(_ json: String) throws -> LauncherPreferences { try JSONDecoder().decode(LauncherPreferences.self, from: Data(json.utf8)) }
    func testCommandSpaceIsTheDefault() throws {
        XCTAssertEqual(LauncherPreferences().shortcut.text, "⌘Space")
        XCTAssertTrue(LauncherPreferences().replacesSpotlight)
        XCTAssertTrue(try read("{}").replacesSpotlight, "From version 1.0, which had no launcher")
    }
    func testTheOldDefaultMovesOnceAndAChoiceStays() throws {
        let old = #""shortcut":{"key":49,"modifiers":6}"#
        XCTAssertEqual(try read("{\(old)}").shortcut, LauncherPreferences.defaultShortcut)
        XCTAssertEqual(try read(#"{"shortcut":{"key":40,"modifiers":8}}"#).shortcut.key, 40, "Keys chosen before stay")
        var chosen = LauncherPreferences()
        chosen.replacesSpotlight = false
        XCTAssertEqual(chosen.shortcut, LauncherPreferences.otherShortcut)
        XCTAssertTrue(chosen.shortcutEnabled)
        let again = try JSONDecoder().decode(LauncherPreferences.self, from: JSONEncoder().encode(chosen))
        XCTAssertFalse(again.replacesSpotlight, "Switched off once, it stays off")
        XCTAssertEqual(again.shortcut, LauncherPreferences.otherShortcut)
        chosen.replacesSpotlight = true
        XCTAssertEqual(chosen.shortcut, LauncherPreferences.defaultShortcut)
    }
    func testSurvivesSavingAndLoading() throws {
        var preferences = LauncherPreferences()
        preferences.shortcutEnabled = false
        preferences.windowGap = 12
        preferences.screenshotsFolder = "/tmp/screens"
        XCTAssertEqual(try JSONDecoder().decode(LauncherPreferences.self, from: JSONEncoder().encode(preferences)), preferences)
    }
}
