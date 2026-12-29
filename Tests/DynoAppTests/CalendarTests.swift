import DynoCore
import Foundation

@objcMembers final class CalendarTests: DynoTestCase {
    private func event(_ start: Double, _ end: Double, from now: Date) -> UpcomingEvent {
        UpcomingEvent(id: "\(start)", title: "Review", start: now.addingTimeInterval(start), end: now.addingTimeInterval(end))
    }
    func testAMeetingIsNowOnlyWhileItLasts() {
        let now = Date(timeIntervalSince1970: 1_793_422_800)
        XCTAssertTrue(event(600, 1800, from: now).timing(at: now).hasPrefix("In 10 min"))
        XCTAssertTrue(event(0, 1800, from: now).timing(at: now).hasPrefix("Now"))
        XCTAssertTrue(event(-1800, 1, from: now).timing(at: now).hasPrefix("Now"))
        for end in [0.0, -1, -7200] { XCTAssertTrue(event(-9000, end, from: now).timing(at: now).hasPrefix("Ended"), "\(end)") }
    }
    /// The list is read once a minute, so a meeting can end before the next reading.
    @MainActor func testAnEndedMeetingLeavesTheAgenda() {
        let calendar = CalendarService(), now = Date(timeIntervalSince1970: 1_793_422_800)
        calendar.events = [event(-3600, 0, from: now), event(-600, 600, from: now), event(3600, 7200, from: now)]
        XCTAssertEqual(calendar.events(at: now).map(\.id), ["-600.0", "3600.0"])
    }
}
