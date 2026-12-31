import DynoCore
import Foundation

@objcMembers final class SavedStateTests: DynoTestCase {
    private func fixture() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/state-1.0.json")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }
    private func decode(_ object: [String: Any]) throws -> SavedState {
        try JSONDecoder().decode(SavedState.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testVersionOneFileKeepsEveryValue() throws {
        let state = try decode(fixture())
        XCTAssertEqual(state.notes, "Fixture note")
        XCTAssertEqual(state.checklist.map(\.title), ["Water the plants"])
        XCTAssertEqual(state.timers.first?.name ?? "", "Tea")
        XCTAssertEqual(state.focus.history.count, 1)
        XCTAssertEqual(state.focus.completedInCycle, 2)
        XCTAssertEqual(state.stopwatch.laps, [3, 9])
        XCTAssertEqual(state.shelf.count, 1)
        XCTAssertEqual(state.launchers.first?.title ?? "", "Example")
        XCTAssertEqual(state.preferences.islandWidth, 240)
        XCTAssertTrue(state.preferences.hiddenTabs.contains(.shelf))
        XCTAssertTrue(state.preferences.onboardingComplete)
    }
    func testLegacyMetronomeAndRemovedTabsMigrateSafely() throws {
        let json = Data(#"{"hiddenTabs":["weather","media","shelf","timers","clipboard"],"metronome":true,"fahrenheit":true}"#.utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: json)
        XCTAssertEqual(prefs.hiddenTabs, [.shelf])
        XCTAssertEqual(prefs.focusSound, .metronome)
    }
    func testAnyMissingFieldFallsBackWithoutLosingTheRest() throws {
        let complete = try fixture()
        for key in complete.keys where key != "notes" {
            var partial = complete
            partial.removeValue(forKey: key)
            XCTAssertEqual(try decode(partial).notes, "Fixture note", "Missing \(key)")
        }
        XCTAssertEqual(try decode([:]).timers.count, 0)
    }
    func testUnknownFieldsFromALaterVersionAreIgnored() throws {
        var later = try fixture()
        later["somethingNew"] = ["a": 1]
        XCTAssertEqual(try decode(later).notes, "Fixture note")
    }
    func testDamagedUserDataThrowsSoTheOriginalIsPreserved() throws {
        var damaged = try fixture()
        damaged["timers"] = "not a list"
        do { _ = try decode(damaged); XCTFail("Damaged timers were silently dropped") } catch {}
    }
    func testDamagedWeatherCacheDoesNotRejectTheFile() throws {
        var damaged = try fixture()
        damaged["weatherCache"] = ["1": 5]
        XCTAssertEqual(try decode(damaged).notes, "Fixture note")
    }
    func testEveryUpdateIsWelcomedOnceAndNewTermsComeFirst() throws {
        var metadata = ReleaseMetadata(), preferences = Preferences()
        metadata.publicRelease = true; metadata.legalReviewApproved = true; metadata.version = "1.2.0"; metadata.buildNumber = "9"
        XCTAssertEqual(WelcomeView.Occasion.due(preferences, metadata), .first)
        preferences = try decode(fixture()).preferences
        preferences.acceptedLegalVersion = "older"
        XCTAssertEqual(WelcomeView.Occasion.due(preferences, metadata), .newTerms)
        preferences.acceptedLegalVersion = metadata.legalVersion
        XCTAssertEqual(WelcomeView.Occasion.due(preferences, metadata), .updated, "A release that kept no record of itself came before")
        preferences.lastRelease = metadata.release
        preferences = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertNil(WelcomeView.Occasion.due(preferences, metadata)) // Once is enough.
        metadata.buildNumber = "10"
        XCTAssertEqual(WelcomeView.Occasion.due(preferences, metadata), .updated)
        XCTAssertEqual(metadata.shortVersion, "1.2")
        metadata.publicRelease = false
        XCTAssertNil(WelcomeView.Occasion.due(preferences, metadata)) // Development builds are not updates.
    }
    @MainActor func testANewVersionIsAnnouncedUntilItsNoticeIsClosed() async throws {
        let store = DynoStore(preview: true)
        var tag = "v99.0.0", status = 200, asked: [URLRequest] = []
        let load: (URLRequest) async throws -> (Data, URLResponse) = { request in
            asked.append(request)
            return (Data(#"{"tag_name":"\#(tag)","html_url":"https://example.com/elsewhere"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let now = Date()
        await store.checkForUpdate(now: now, load: load)
        XCTAssertEqual(store.updateNotice, "99.0.0")
        XCTAssertEqual(store.state.preferences.updateCheckedAt, now)
        XCTAssertEqual(asked[0].url?.absoluteString, "https://api.github.com/repos/SaryamTech/Dyno/releases/latest")
        XCTAssertEqual(asked[0].value(forHTTPHeaderField: "User-Agent"), "Dyno")
        store.dismissUpdate()
        XCTAssertNil(store.updateNotice)
        XCTAssertEqual(store.availableUpdate, "99.0.0")
        tag = "v99.0.1"
        await store.checkForUpdate(now: now, load: load)
        XCTAssertEqual(store.updateNotice, "99.0.1")
        // Neither a failure nor nonsense takes back what is known.
        for (nextTag, nextStatus) in [("v100.0.0", 403), ("nightly", 200)] {
            tag = nextTag; status = nextStatus
            await store.checkForUpdate(now: now.addingTimeInterval(9), load: load)
            XCTAssertEqual(store.updateNotice, "99.0.1")
            XCTAssertEqual(store.state.preferences.updateCheckedAt, now)
        }
        tag = "v0.1.0"; status = 200
        await store.checkForUpdate(now: now, load: load)
        XCTAssertNil(store.availableUpdate)
    }
    func testVersionsAreComparedByNumberOnceADay() {
        for (new, old, expected) in [("1.10.0", "1.9.9", true), ("1.1.0", "1.1.0", false), ("1.0.9", "1.1.0", false), ("2.0.0", "1.99.99", true), ("1.2", "1.1.0", false), ("1.2.0-beta", "1.1.0", false), ("", "1.1.0", false)] {
            XCTAssertEqual(AppUpdate.isNewer(new, than: old), expected)
        }
        XCTAssertNil(AppUpdate.version(in: Data("[]".utf8)))
        let now = Date()
        XCTAssertTrue(AppUpdate.isDue(last: nil, now: now))
        XCTAssertFalse(AppUpdate.isDue(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(AppUpdate.isDue(last: now.addingTimeInterval(-86400), now: now))
        XCTAssertTrue(AppUpdate.isDue(last: now.addingTimeInterval(900_000), now: now))
    }
    func testStateRoundTrips() throws {
        let state = try decode(fixture())
        let restored = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.notes, state.notes)
        XCTAssertEqual(restored.timers, state.timers)
        XCTAssertEqual(restored.focus, state.focus)
    }
}
