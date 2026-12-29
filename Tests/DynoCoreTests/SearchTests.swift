import Foundation
@testable import DynoCore

@objcMembers final class SearchTests: DynoTestCase {
    private func score(_ query: String, _ text: String) -> Double? { SearchQuery(query).score(SearchText(text)) }
    private func best(_ query: String, _ texts: [String]) -> String {
        texts.compactMap { text in score(query, text).map { (text, $0) } }.max { $0.1 < $1.1 }?.0 ?? ""
    }

    /// The quick look at which letters occur may only turn away what cannot match anyway.
    func testLettersThatAreMissingAreTurnedAwayAndOthersAreNot() {
        XCTAssertNil(score("heartz", "Red heart"))
        XCTAssertNil(score("é ?", "Red heart"))
        XCTAssertNotNil(score("rdhrt", "Red heart"))
        XCTAssertNotNil(score("日本", "地図: 日本"))
        XCTAssertNotNil(score("ёлка", "Ёлка на снегу"))
        XCTAssertNotNil(score("50%", "Save 50%"))
        XCTAssertNil(score("trhea", "Red heart"))
    }
    func testMatchesAreOrderedByHowWellTheyFit() {
        let exact = score("notes", "Notes") ?? 0, prefix = score("not", "Notes") ?? 0
        let word = score("not", "Sticky Notes") ?? 0, inside = score("ote", "Notes") ?? 0, scattered = score("nts", "Notes") ?? 0
        XCTAssertTrue(exact > prefix && prefix > word && word > inside && inside > scattered && scattered > 0, "\(exact) \(prefix) \(word) \(inside) \(scattered)")
    }
    func testInitialsFindMultiWordNames() {
        XCTAssertEqual(best("vsc", ["Visual Studio Code", "Vesicle", "Movies Cache"]), "Visual Studio Code")
        XCTAssertEqual(best("gp", ["GitHub Profile", "Graph", "Stage Prop"]), "GitHub Profile")
    }
    func testCamelCaseCountsAsWordStart() {
        XCTAssertTrue((score("tube", "YouTube") ?? 0) > (score("tube", "Xtubex") ?? 1))
    }
    func testCaseAndAccentsAreIgnored() {
        XCTAssertNotNil(score("cafe", "Café"))
        XCTAssertNotNil(score("ÜBER", "uber"))
    }
    func testLettersMustAppearInOrder() {
        XCTAssertNil(score("ba", "ab"))
        XCTAssertNil(score("safarix", "Safari"))
    }
    func testWordsMayBeTypedInAnyOrder() {
        XCTAssertNotNil(score("code visual", "Visual Studio Code"))
        XCTAssertNil(score("code zebra", "Visual Studio Code"))
    }
    func testEmptyQueryMatchesNothing() {
        XCTAssertTrue(SearchQuery("  ").isEmpty)
        XCTAssertNil(score("", "Notes"))
    }
    func testKeywordsMatchButRankBelowTitles() {
        let entry = SearchEntry(title: "System Settings", keywords: ["preferences"])
        XCTAssertNotNil(SearchQuery("pref").score(entry))
        XCTAssertTrue((SearchQuery("pref").score(SearchEntry(title: "Preferences")) ?? 0) > (SearchQuery("pref").score(entry) ?? 1))
    }
    func testAliasBeatsEverythingWhenTypedExactly() {
        let aliased = SearchEntry(title: "Window Layouts", alias: "n")
        XCTAssertTrue((SearchQuery("n").score(aliased) ?? 0) > (SearchQuery("n").score(SearchEntry(title: "N")) ?? 1))
    }

    private let day: TimeInterval = 86400
    func testUseRaisesRankAndFadesWithTime() {
        var usage = UsageRanking()
        let now = Date(timeIntervalSince1970: 1_000_000)
        usage.record("a", query: "x", at: now)
        let fresh = usage.boosts(for: "", at: now)["a"]
        XCTAssertTrue(fresh > 0)
        XCTAssertTrue(usage.boosts(for: "", at: now.addingTimeInterval(60 * day))["a"] < fresh / 4)
        XCTAssertEqual(usage.boosts(for: "", at: now)["b"], 0)
    }
    func testChoiceForTheSameLettersIsLearned() {
        var usage = UsageRanking()
        let now = Date(timeIntervalSince1970: 1_000_000)
        for _ in 0..<6 { usage.record("popular", query: "", at: now) }
        usage.record("chosen", query: "te", at: now)
        XCTAssertTrue(usage.boosts(for: "te", at: now)["chosen"] > usage.boosts(for: "te", at: now)["popular"])
        XCTAssertTrue(usage.boosts(for: "t", at: now)["chosen"] > 0, "A shorter prefix should already help")
    }
    func testRankingNeverLiftsAPoorMatchAboveAnExactName() {
        var usage = UsageRanking()
        let now = Date()
        for _ in 0..<500 { usage.record("often", query: "", at: now) }
        let exact = SearchQuery("mail").score(SearchText("Mail")) ?? 0
        let scattered = SearchQuery("mail").score(SearchText("Make animated icon list")) ?? 0
        XCTAssertTrue(exact > scattered + usage.boosts(for: "mail", at: now)["often"])
    }
    func testUsageRoundTripsAndStaysBounded() throws {
        var usage = UsageRanking()
        for index in 0..<900 { usage.record("item\(index)", query: "q\(index)", at: Date(timeIntervalSince1970: Double(index) * 100)) }
        XCTAssertTrue(usage.itemCount <= 500)
        let restored = try JSONDecoder().decode(UsageRanking.self, from: JSONEncoder().encode(usage))
        XCTAssertEqual(restored, usage)
    }

    func testFilesOfProgramsAreNotOffered() {
        for path in ["/Users/me/Library/Caches/readme.txt", "/Users/me/site/node_modules/left-pad/README.md", "/Users/me/.config/readme", "/Users/me/app/.git/readme"] {
            XCTAssertFalse(FileMatches.isOffered(path, home: "/Users/me"), path)
        }
        for path in ["/Users/me/readme.md", "/Users/me/Library of books/readme.md", "/Users/me/Work/node_modules.txt"] { XCTAssertTrue(FileMatches.isOffered(path, home: "/Users/me"), path) }
    }
    func testFilesThatBeginWithTheTextComeFirst() {
        let paths = ["/a/unread.txt", "/a/My reading list.txt", "/a/Reading.pdf", "/a/Reading.pdf", "/b/Reading.pdf", "/a/rxexaxd.txt", "/a/budget.txt"]
        XCTAssertEqual(FileMatches.ranked(paths, for: "read"), ["/a/Reading.pdf", "/b/Reading.pdf", "/a/My reading list.txt", "/a/unread.txt"], "Beginning, then a word, then inside; newest first among equals")
        XCTAssertEqual(FileMatches.ranked(paths, for: "reading li"), ["/a/My reading list.txt"])
        // Thousands of newer matches elsewhere in the name do not push a good one out.
        let many = (0..<5000).map { "/a/my read \($0).txt" } + ["/a/Reader.app"]
        XCTAssertEqual(FileMatches.ranked(many, for: "read").first, "/a/Reader.app")
    }
}
