import Foundation
@testable import DynoCore

@objcMembers final class ClockTests: DynoTestCase {
    private let origin = Date(timeIntervalSince1970: 1_000_000)

    func testTimerDeadlineIncludesSleep() {
        var timer = Countdown(name: "Tea", duration: 300)
        timer.start(at: origin)
        XCTAssertEqual(timer.remaining(at: origin.addingTimeInterval(200)), 100)
        XCTAssertTrue(timer.tick(at: origin.addingTimeInterval(1000)))
        XCTAssertTrue(timer.completed)
        XCTAssertEqual(timer.remaining(at: origin.addingTimeInterval(1000)), 0)
        XCTAssertFalse(timer.tick(at: origin.addingTimeInterval(1001)))
    }
    func testPauseResumePreservesRemainingTime() {
        var timer = Countdown(name: "Tea", duration: 300)
        timer.start(at: origin)
        timer.pause(at: origin.addingTimeInterval(40))
        XCTAssertEqual(timer.remaining(at: origin.addingTimeInterval(500)), 260)
        timer.start(at: origin.addingTimeInterval(500))
        XCTAssertEqual(timer.remaining(at: origin.addingTimeInterval(510)), 250)
    }
    func testStartIsIdempotent() {
        var timer = Countdown(name: "Tea", duration: 300)
        timer.start(at: origin)
        timer.start(at: origin.addingTimeInterval(20))
        XCTAssertEqual(timer.deadline, origin.addingTimeInterval(300))
    }
    func testCompletedTimerRequiresRestart() {
        var timer = Countdown(name: "Tea", duration: 10)
        timer.start(at: origin)
        timer.tick(at: origin.addingTimeInterval(10))
        timer.start(at: origin.addingTimeInterval(20))
        XCTAssertFalse(timer.isRunning)
        timer.restart(at: origin.addingTimeInterval(30))
        XCTAssertFalse(timer.completed)
        XCTAssertEqual(timer.deadline, origin.addingTimeInterval(40))
    }
    func testTimerSurvivesPersistence() throws {
        var timer = Countdown(name: "Persisted", duration: 300)
        timer.start(at: origin)
        let restored = try JSONDecoder().decode(Countdown.self, from: JSONEncoder().encode(timer))
        XCTAssertEqual(timer, restored)
        XCTAssertEqual(restored.remaining(at: origin.addingTimeInterval(200)), 100)
    }
    func testProgressIsClamped() {
        var timer = Countdown(name: "Tea", duration: 300)
        timer.start(at: origin)
        XCTAssertEqual(timer.progress(at: origin.addingTimeInterval(-100)), 0)
        XCTAssertEqual(timer.progress(at: origin.addingTimeInterval(150)), 0.5)
        XCTAssertEqual(timer.progress(at: origin.addingTimeInterval(900)), 1)
    }
    func testDefaultFocusRhythm() {
        let engine = FocusEngine()
        XCTAssertEqual(engine.configuration.workMinutes, 25)
        XCTAssertEqual(engine.configuration.shortBreakMinutes, 5)
        XCTAssertEqual(engine.configuration.longBreakMinutes, 15)
        XCTAssertEqual(engine.configuration.sessionsBeforeLongBreak, 4)
        XCTAssertFalse(engine.clock.isRunning)
    }
    func testFourCompletedSessionsProduceLongBreak() {
        var engine = FocusEngine()
        var now = origin
        for index in 1...4 {
            engine.toggle(at: now)
            now = now.addingTimeInterval(1500)
            XCTAssertEqual(engine.tick(at: now), .work)
            XCTAssertEqual(engine.completedInCycle, index)
            XCTAssertEqual(engine.phase, index == 4 ? .longBreak : .shortBreak)
            XCTAssertFalse(engine.clock.isRunning)
            if index < 4 {
                engine.toggle(at: now)
                now = now.addingTimeInterval(300)
                XCTAssertEqual(engine.tick(at: now), .shortBreak)
                XCTAssertEqual(engine.phase, .work)
            }
        }
        XCTAssertEqual(engine.history.count, 4)
        engine.toggle(at: now)
        XCTAssertEqual(engine.tick(at: now.addingTimeInterval(900)), .longBreak)
        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertEqual(engine.phase, .work)
    }
    func testSkipDoesNotRecordWorkOrAdvanceCount() {
        var engine = FocusEngine()
        engine.toggle(at: origin)
        engine.skip(at: origin.addingTimeInterval(120))
        XCTAssertEqual(engine.phase, .shortBreak)
        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertTrue(engine.history.isEmpty)
        XCTAssertFalse(engine.clock.isRunning)
        engine.skip(at: origin.addingTimeInterval(130))
        XCTAssertEqual(engine.phase, .work)
    }
    func testRestartUsesChangedDuration() {
        var engine = FocusEngine()
        engine.toggle(at: origin)
        engine.configuration.workMinutes = 50
        XCTAssertEqual(engine.clock.duration, 1500)
        engine.restart(at: origin.addingTimeInterval(100))
        XCTAssertEqual(engine.clock.duration, 3000)
        XCTAssertTrue(engine.clock.isRunning)
        XCTAssertTrue(engine.history.isEmpty)
    }
    func testAutoAdvanceOnlyCompletesOnePhaseAfterLongSleep() {
        var configuration = FocusConfiguration()
        configuration.autoStartBreaks = true
        configuration.autoStartWork = true
        var engine = FocusEngine(configuration: configuration)
        engine.toggle(at: origin)
        let wake = origin.addingTimeInterval(86400)
        XCTAssertEqual(engine.tick(at: wake), .work)
        XCTAssertEqual(engine.history.count, 1)
        XCTAssertEqual(engine.history.first?.endedAt, origin.addingTimeInterval(1500))
        XCTAssertEqual(engine.phase, .shortBreak)
        XCTAssertEqual(engine.clock.remaining(at: wake), 300)
        XCTAssertNil(engine.tick(at: wake))
    }
    func testFocusHistoryAndStateSurvivePersistence() throws {
        var engine = FocusEngine()
        engine.task = "Write Dyno"
        engine.toggle(at: origin)
        engine.tick(at: origin.addingTimeInterval(1500))
        let restored = try JSONDecoder().decode(FocusEngine.self, from: JSONEncoder().encode(engine))
        XCTAssertEqual(engine, restored)
        XCTAssertEqual(restored.history.first?.task, "Write Dyno")
    }
    func testResetPreservesHistory() {
        var engine = FocusEngine()
        engine.toggle(at: origin)
        engine.tick(at: origin.addingTimeInterval(1500))
        engine.resetCycle()
        XCTAssertEqual(engine.phase, .work)
        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertEqual(engine.history.count, 1)
        XCTAssertFalse(engine.clock.isRunning)
        engine.clearHistory()
        XCTAssertTrue(engine.history.isEmpty)
    }
    func testStopwatchPauseResumeAndLaps() {
        var stopwatch = Stopwatch()
        stopwatch.toggle(at: origin)
        stopwatch.lap(at: origin.addingTimeInterval(30))
        stopwatch.toggle(at: origin.addingTimeInterval(60))
        XCTAssertEqual(stopwatch.elapsed(at: origin.addingTimeInterval(500)), 60)
        XCTAssertEqual(stopwatch.laps, [30])
        stopwatch.toggle(at: origin.addingTimeInterval(500))
        XCTAssertEqual(stopwatch.elapsed(at: origin.addingTimeInterval(510)), 70)
        stopwatch.reset()
        XCTAssertFalse(stopwatch.isRunning)
        XCTAssertEqual(stopwatch.elapsed(at: origin), 0)
        XCTAssertTrue(stopwatch.laps.isEmpty)
    }
    func testFormatting() {
        XCTAssertEqual(clockText(-10), "00:00")
        XCTAssertEqual(clockText(59.1), "01:00")
        XCTAssertEqual(clockText(3601), "1:00:01")
        XCTAssertEqual(clockText(.nan), "00:00")
        XCTAssertEqual(clockText(.infinity), "00:00")
        XCTAssertFalse(clockText(1e100).isEmpty)
    }
    func testWeatherCodeMapping() {
        XCTAssertEqual(WeatherCondition(code: 0), .clear)
        XCTAssertEqual(WeatherCondition(code: 3), .cloudy)
        XCTAssertEqual(WeatherCondition(code: 45), .fog)
        XCTAssertEqual(WeatherCondition(code: 61), .rain)
        XCTAssertEqual(WeatherCondition(code: 75), .snow)
        XCTAssertEqual(WeatherCondition(code: 85), .snow)
        XCTAssertEqual(WeatherCondition(code: 95), .storm)
        XCTAssertEqual(WeatherCondition(code: 0).symbol(isDay: false), "moon.stars.fill")
        XCTAssertEqual(WeatherCondition(code: 999), .unknown)
    }
    func testPausedClockDoesNotComplete() {
        var timer = Countdown(name: "Paused", duration: 60)
        timer.start(at: origin)
        timer.pause(at: origin.addingTimeInterval(30))
        XCTAssertFalse(timer.tick(at: origin.addingTimeInterval(900)))
        XCTAssertFalse(timer.completed)
        XCTAssertEqual(timer.remaining(at: origin), 30)
    }
    func testFocusPauseAndResume() {
        var engine = FocusEngine()
        engine.toggle(at: origin)
        engine.toggle(at: origin.addingTimeInterval(300))
        XCTAssertEqual(engine.clock.remaining(at: origin.addingTimeInterval(500)), 1200)
        XCTAssertNil(engine.tick(at: origin.addingTimeInterval(500)))
        engine.toggle(at: origin.addingTimeInterval(600))
        XCTAssertEqual(engine.tick(at: origin.addingTimeInterval(1800)), .work)
        XCTAssertEqual(engine.history.count, 1)
    }
    func testAutoStartWorkAfterBreak() {
        var configuration = FocusConfiguration()
        configuration.autoStartWork = true
        var engine = FocusEngine(configuration: configuration)
        engine.skip(at: origin)
        engine.toggle(at: origin)
        XCTAssertEqual(engine.tick(at: origin.addingTimeInterval(300)), .shortBreak)
        XCTAssertTrue(engine.clock.isRunning)
        XCTAssertEqual(engine.phase, .work)
    }
    func testStopwatchPersistenceAndPausedLaps() throws {
        var stopwatch = Stopwatch()
        stopwatch.lap(at: origin)
        XCTAssertTrue(stopwatch.laps.isEmpty)
        stopwatch.toggle(at: origin)
        let restored = try JSONDecoder().decode(Stopwatch.self, from: JSONEncoder().encode(stopwatch))
        XCTAssertEqual(restored.elapsed(at: origin.addingTimeInterval(100)), 100)
    }
    func testWeatherPayloadDecoding() throws {
        let payload = """
        {"current":{"time":"2026-10-30T12:00","temperature_2m":18.5,"apparent_temperature":17.2,"relative_humidity_2m":65,"is_day":1,"weather_code":61,"wind_speed_10m":12},"hourly":{"time":["2026-10-30T12:00"],"temperature_2m":[18.5],"weather_code":[61],"precipitation_probability":[80]},"daily":{"time":["2026-10-30"],"weather_code":[61],"temperature_2m_max":[20],"temperature_2m_min":[12]},"timezone":"Europe/London"}
        """
        let forecast = try JSONDecoder().decode(WeatherForecast.self, from: Data(payload.utf8))
        XCTAssertEqual(forecast.condition, .rain)
        XCTAssertEqual(forecast.current.temperature_2m, 18.5)
        XCTAssertEqual(forecast.hourly.precipitation_probability, [80])
        let roundTrip = try JSONDecoder().decode(WeatherForecast.self, from: JSONEncoder().encode(forecast))
        XCTAssertEqual(roundTrip.timezone, "Europe/London")
    }

    func testNotchedIslandIsCenteredAndAttached() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let metrics = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: false, hovering: false, hasClock: false)
        XCTAssertEqual(metrics.frame.midX, screen.midX)
        XCTAssertEqual(metrics.frame.maxY, screen.maxY)
        XCTAssertEqual(metrics.notchWidth, 180)
        XCTAssertEqual(metrics.headerHeight, 44)
        XCTAssertEqual(metrics.frame.width, 252, "Room for the logo between the edge and the notch")
    }
    func testFloatingModeDoesNotReservePhysicalNotch() {
        let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: true, compactWidth: 220, expanded: false, hovering: false, hasClock: false)
        XCTAssertEqual(metrics.notchWidth, 0)
        XCTAssertEqual(metrics.frame.width, 220)
        XCTAssertEqual(metrics.frame.maxY, 974)
        XCTAssertEqual(metrics.headerHeight, 44)
    }
    func testLiveClockReservesSymmetricNotchWings() {
        let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: false, hovering: false, hasClock: true)
        XCTAssertEqual(metrics.frame.width, 364)
        XCTAssertEqual((metrics.frame.width - metrics.notchWidth) / 2 - 24, 68)
    }
    func testExpandedIslandFitsNegativeOriginDisplay() {
        let screen = CGRect(x: -1920, y: 120, width: 1920, height: 1080)
        let metrics = IslandMetrics.make(screen: screen, visibleHeight: 1000, physicalNotchWidth: 0, safeTop: 0, floating: false, compactWidth: 220, expanded: true, hovering: false, hasClock: false)
        XCTAssertEqual(metrics.frame.midX, screen.midX)
        XCTAssertEqual(metrics.frame.width, 560)
        XCTAssertEqual(metrics.frame.height, 500)
        XCTAssertEqual(metrics.frame.maxY, screen.maxY - 8)
    }
    func testHoverWidensAndThickensIsland() {
        let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), visibleHeight: 1000, physicalNotchWidth: 0, safeTop: 0, floating: false, compactWidth: 220, expanded: false, hovering: true, hasClock: false)
        XCTAssertEqual(metrics.frame.width, 244)
        XCTAssertEqual(metrics.frame.height, 50)
    }
    func testIslandClampsToSmallDisplay() {
        let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 400, height: 300), visibleHeight: 250, physicalNotchWidth: 0, safeTop: 0, floating: true, compactWidth: 220, expanded: true, hovering: false, hasClock: false)
        XCTAssertEqual(metrics.frame.width, 368)
        XCTAssertEqual(metrics.frame.height, 220)
    }
    func testShowShortcutNeverTogglesVisibleIslandClosed() {
        XCTAssertTrue(IslandShortcutPolicy.shouldExpand(forceShow: true, expanded: true, visible: true, onActiveSpace: true, sameDisplay: true))
    }
    func testToggleShortcutClosesOnlyVisibleCurrentIsland() {
        XCTAssertFalse(IslandShortcutPolicy.shouldExpand(forceShow: false, expanded: true, visible: true, onActiveSpace: true, sameDisplay: true))
        XCTAssertTrue(IslandShortcutPolicy.shouldExpand(forceShow: false, expanded: false, visible: true, onActiveSpace: true, sameDisplay: true))
    }
    func testShortcutRevealsHiddenIslandAndOtherSpace() {
        XCTAssertTrue(IslandShortcutPolicy.shouldExpand(forceShow: false, expanded: true, visible: false, onActiveSpace: true, sameDisplay: true))
        XCTAssertTrue(IslandShortcutPolicy.shouldExpand(forceShow: false, expanded: true, visible: true, onActiveSpace: false, sameDisplay: true))
        XCTAssertTrue(IslandShortcutPolicy.shouldExpand(forceShow: false, expanded: true, visible: true, onActiveSpace: true, sameDisplay: false))
    }
    func testAppearanceModesRoundTrip() throws {
        XCTAssertEqual(IslandAppearance.allCases.count, 3)
        for appearance in IslandAppearance.allCases {
            let restored = try JSONDecoder().decode(IslandAppearance.self, from: JSONEncoder().encode(appearance))
            XCTAssertEqual(restored, appearance)
        }
    }

    func testAllTabsHaveTheSameSize() {
        for layout in IslandLayout.allCases {
            XCTAssertEqual(layout.expandedSize, CGSize(width: 560, height: 500))
        }
    }
    func testAllPanelLayoutsPreserveTopAnchorAndFitDisplay() {
        let screen = CGRect(x: -1512, y: 200, width: 1512, height: 982)
        for layout in IslandLayout.allCases {
            let metrics = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: true, hovering: false, hasClock: false, layout: layout)
            XCTAssertEqual(metrics.frame.maxY, screen.maxY)
            XCTAssertEqual(metrics.frame.midX, screen.midX)
            XCTAssertEqual(metrics.frame.size, layout.expandedSize)
        }
    }
    func testWindowHoldsBothShapesDuringAChange() {
        let small = CGRect(x: 634, y: 938, width: 244, height: 44), large = CGRect(x: 476, y: 482, width: 560, height: 500)
        XCTAssertEqual(IslandMetrics.window(holding: small, and: large), large)
        XCTAssertEqual(IslandMetrics.window(holding: large, and: small), large, "Closing starts from the full window")
        let otherDisplay = small.offsetBy(dx: 1512, dy: 0), floating = small.offsetBy(dx: 0, dy: -8)
        XCTAssertEqual(IslandMetrics.window(holding: large, and: otherDisplay), otherDisplay)
        XCTAssertEqual(IslandMetrics.window(holding: large, and: floating), floating)
    }
    func testUtilityLayoutClampsOnSmallDisplays() {
        for layout in IslandLayout.allCases {
            let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 400, height: 300), visibleHeight: 250, physicalNotchWidth: 0, safeTop: 0, floating: true, compactWidth: 220, expanded: true, hovering: false, hasClock: false, layout: layout)
            XCTAssertEqual(metrics.frame.width, 368)
            XCTAssertEqual(metrics.frame.height, 220)
        }
    }
    func testLayoutChangesDoNotAlterCollapsedIsland() {
        let frames = IslandLayout.allCases.map { layout in
            IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: false, hovering: false, hasClock: false, layout: layout).frame
        }
        XCTAssertTrue(frames.allSatisfy { $0 == frames.first })
    }
    func testNotchedHoverPreservesTopAnchor() {
        let screen = CGRect(x: -1512, y: 200, width: 1512, height: 982)
        let resting = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: false, hovering: false, hasClock: false)
        let hovered = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: false, hovering: true, hasClock: false)
        XCTAssertEqual(hovered.frame.width - resting.frame.width, 24)
        XCTAssertEqual(hovered.frame.height - resting.frame.height, 6)
        XCTAssertEqual(hovered.frame.maxY, screen.maxY)
        XCTAssertEqual(hovered.frame.midX, screen.midX)
        XCTAssertEqual(hovered.headerHeight, resting.headerHeight)
    }
    func testFloatingHoverKeepsHeaderContentStable() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let resting = IslandMetrics.make(screen: screen, visibleHeight: 1000, physicalNotchWidth: 0, safeTop: 0, floating: true, compactWidth: 220, expanded: false, hovering: false, hasClock: false)
        let hovered = IslandMetrics.make(screen: screen, visibleHeight: 1000, physicalNotchWidth: 0, safeTop: 0, floating: true, compactWidth: 220, expanded: false, hovering: true, hasClock: false)
        XCTAssertEqual(resting.headerHeight, hovered.headerHeight)
        XCTAssertEqual(hovered.frame.height - resting.frame.height, 6)
        XCTAssertEqual(resting.frame.maxY, hovered.frame.maxY)
    }
    func testCompactHeaderScalesContinuouslyWithVisibleHeight() {
        for step in 0...12 {
            let height = CGFloat(44) + CGFloat(step) / 2
            let size = CGSize(width: 220 + CGFloat(step) * 2, height: height)
            let metrics = IslandHeaderContentMetrics.make(size: size, restingHeight: 44, notchWidth: 0, expanded: false)
            XCTAssertTrue(abs(metrics.scale - height / 44) < 0.000001)
            XCTAssertTrue(abs(metrics.symbolSize - 18 * height / 44) < 0.000001)
            XCTAssertEqual(metrics.height, height)
            let returning = IslandHeaderContentMetrics.make(size: size, restingHeight: 44, notchWidth: 0, expanded: false)
            XCTAssertEqual(metrics, returning)
        }
    }
    func testCompactHeaderMirrorsIconsAndKeepsNotchClear() {
        for notchWidth: CGFloat in [0, 180] {
            for hasClock in [false, true] {
                let baseWidth: CGFloat = notchWidth > 0 ? notchWidth + (hasClock ? 184 : 64) : 220
                for step in 0...12 {
                    let size = CGSize(width: baseWidth + CGFloat(step) * 2, height: 44 + CGFloat(step) / 2)
                    let metrics = IslandHeaderContentMetrics.make(size: size, restingHeight: 44, notchWidth: notchWidth, expanded: false)
                    let leadingCenter = metrics.horizontalInset + metrics.symbolSize / 2
                    let trailingCenter = metrics.playbackTrailingInset + metrics.playbackWidth / 2
                    XCTAssertTrue(abs(leadingCenter - trailingCenter) < 0.000001)
                    if notchWidth > 0 {
                        let wingWidth = (size.width - notchWidth) / 2
                        XCTAssertTrue(metrics.horizontalInset + metrics.symbolSize <= wingWidth - 6 + 0.000001)
                        XCTAssertTrue(metrics.playbackTrailingInset + metrics.playbackWidth <= wingWidth + 0.000001)
                    }
                }
            }
        }
    }
    func testExpandedHeaderDoesNotUseCompactHoverScaling() {
        for notchWidth: CGFloat in [0, 180] {
            let metrics = IslandHeaderContentMetrics.make(size: CGSize(width: 560, height: 36), restingHeight: 36, notchWidth: notchWidth, expanded: true)
            XCTAssertEqual(metrics.scale, 1)
            XCTAssertEqual(metrics.symbolSize, 18)
            XCTAssertEqual(metrics.horizontalInset, notchWidth > 0 ? 30 : 20)
        }
        let overshoot = IslandHeaderContentMetrics.make(size: CGSize(width: 560, height: 500), restingHeight: 44, notchWidth: 0, expanded: false)
        XCTAssertEqual(overshoot.scale, 1.2)
    }
    func testSwipeTriggersOnceAndIgnoresMomentum() {
        var tracker = IslandSwipeTracker()
        XCTAssertNil(tracker.consume(horizontal: -20, vertical: 1, timestamp: 1, began: true))
        XCTAssertEqual(tracker.consume(horizontal: -35, vertical: 1, timestamp: 1.02), 1)
        XCTAssertNil(tracker.consume(horizontal: -90, vertical: 0, timestamp: 1.04))
        XCTAssertNil(tracker.consume(horizontal: 0, vertical: 0, timestamp: 1.06, ended: true))
        XCTAssertNil(tracker.consume(horizontal: -100, vertical: 0, timestamp: 1.08, momentum: true))
        XCTAssertEqual(tracker.consume(horizontal: 60, vertical: 0, timestamp: 2, began: true), -1)
    }
    func testVerticalAndSmallScrollsDoNotChangeTabs() {
        var tracker = IslandSwipeTracker()
        XCTAssertNil(tracker.consume(horizontal: 10, vertical: 100, timestamp: 1, began: true))
        XCTAssertNil(tracker.consume(horizontal: 60, vertical: 60, timestamp: 1.1, ended: true))
        XCTAssertNil(tracker.consume(horizontal: 20, vertical: 0, timestamp: 2, began: true, ended: true))
        XCTAssertNil(tracker.consume(horizontal: .nan, vertical: 0, timestamp: 3))
    }
    func testDiscreteHorizontalScrollResetsBetweenGestures() {
        var tracker = IslandSwipeTracker()
        XCTAssertEqual(tracker.consume(horizontal: -60, vertical: 0, timestamp: 1, phased: false), 1)
        XCTAssertNil(tracker.consume(horizontal: -60, vertical: 0, timestamp: 1.05, phased: false))
        XCTAssertEqual(tracker.consume(horizontal: 60, vertical: 0, timestamp: 2, phased: false), -1)
    }
    func testVerticalScrollLocksAxisAgainstDiagonalJitter() {
        var tracker = IslandSwipeTracker()
        XCTAssertNil(tracker.consume(horizontal: -2, vertical: 10, timestamp: 1, began: true))
        XCTAssertFalse(tracker.isHorizontal, "Vertical gesture locks vertical and never swallows scroll")
        XCTAssertNil(tracker.consume(horizontal: -60, vertical: 4, timestamp: 1.02))
        XCTAssertFalse(tracker.isHorizontal)
        XCTAssertNil(tracker.consume(horizontal: -40, vertical: 0, timestamp: 1.04, ended: true))
        XCTAssertNil(tracker.consume(horizontal: -20, vertical: 1, timestamp: 2, began: true))
        XCTAssertTrue(tracker.isHorizontal, "Clean horizontal gesture locks horizontal")
        XCTAssertEqual(tracker.consume(horizontal: -35, vertical: 1, timestamp: 2.02), 1)
    }
    func testFastVerticalMomentumResistsAccidentalHorizontalLock() {
        var tracker = IslandSwipeTracker()
        XCTAssertNil(tracker.consume(horizontal: 0, vertical: -40, timestamp: 1, began: true))
        XCTAssertNil(tracker.consume(horizontal: 0, vertical: -50, timestamp: 1.02, ended: true))
        XCTAssertNil(tracker.consume(horizontal: 0, vertical: -30, timestamp: 1.08, momentum: true))
        // Rapid repeat flick during coasting with slight diagonal drift stays unlocked and never swallows scroll.
        XCTAssertNil(tracker.consume(horizontal: -24, vertical: -6, timestamp: 1.12, began: true))
        XCTAssertFalse(tracker.isHorizontal)
        XCTAssertNil(tracker.consume(horizontal: -4, vertical: -30, timestamp: 1.14))
        XCTAssertFalse(tracker.isHorizontal)
    }
    func testSystemMediaSnapshotMapsNativePlayer() throws {
        let data = Data("""
        {"title":"Test song","artist":"Artist","playing":true,"processIdentifier":123,"bundleIdentifier":"com.apple.Music","elapsedTime":12,"elapsedTimeNow":14,"duration":120}
        """.utf8)
        let snapshot = try JSONDecoder().decode(SystemMediaSnapshot.self, from: data)
        let track = snapshot.track(sourceName: "Music")
        XCTAssertEqual(snapshot.applicationIdentifier, "com.apple.Music")
        XCTAssertEqual(track?.title, "Test song")
        XCTAssertEqual(track?.author, "Artist")
        XCTAssertEqual(track?.position, 14)
        XCTAssertEqual(track?.paused, false)
        XCTAssertEqual(track?.duration, 120)
        XCTAssertEqual(track?.url, "")
    }
    func testSystemMediaStreamLineCarriesItsOwnClock() throws {
        let line = Data("""
        {"type":"data","diff":false,"payload":{"title":"Song","playing":true,"playbackRate":2,"processIdentifier":9,"elapsedTimeMicros":10000000,"durationMicros":60000000,"timestampEpochMicros":1000000000}}
        """.utf8)
        let snapshot = try SystemMediaSnapshot.streamed(line)
        XCTAssertEqual(snapshot?.track(sourceName: "Player", at: Date(timeIntervalSince1970: 1005))?.position, 20)
        XCTAssertEqual(snapshot?.track(sourceName: "Player", at: Date(timeIntervalSince1970: 990))?.position, 10)
        XCTAssertEqual(snapshot?.track(sourceName: "Player", at: Date(timeIntervalSince1970: 9000))?.position, 60)
        XCTAssertEqual(snapshot?.track(sourceName: "Player")?.duration, 60)
    }
    func testSystemMediaStreamPausedPositionStandsStill() throws {
        let line = Data("""
        {"type":"data","diff":false,"payload":{"title":"Song","playing":false,"playbackRate":1,"elapsedTimeMicros":10000000,"timestampEpochMicros":1000000000}}
        """.utf8)
        XCTAssertEqual(try SystemMediaSnapshot.streamed(line)?.track(sourceName: "Player", at: Date(timeIntervalSince1970: 5000))?.position, 10)
    }
    func testSystemMediaStreamReportsNothingPlayingAndRejectsGarbage() throws {
        XCTAssertNil(try SystemMediaSnapshot.streamed(Data(#"{"type":"data","diff":false,"payload":{}}"#.utf8)))
        XCTAssertNil(try SystemMediaSnapshot.streamed(Data(#"{"type":"data","diff":false,"payload":{"playing":true,"processIdentifier":4}}"#.utf8)))
        XCTAssertNil(try? SystemMediaSnapshot.streamed(Data("not json".utf8)))
    }
    func testPlaybackActionsMatchPausedAndPlayingStates() {
        var track = BrowserMediaTrack(title: "Track", author: "Artist", paused: false, position: 12, duration: 120, url: "")
        XCTAssertEqual(track.playbackActionSymbol, "pause.fill")
        XCTAssertEqual(track.playbackActionLabel, "Pause")
        XCTAssertEqual(track.playbackStateLabel, "Playing")
        track.paused = true
        XCTAssertEqual(track.playbackActionSymbol, "play.fill")
        XCTAssertEqual(track.playbackActionLabel, "Play")
        XCTAssertEqual(track.playbackStateLabel, "Paused")
    }
    func testDinosaurMarkHasEyeCutoutAndBlink() {
        let rect = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let open = DinosaurMark.path(in: rect)
        let closed = DinosaurMark.path(in: rect, eyeOpenness: 0.08)
        XCTAssertTrue(open.contains(CGPoint(x: 500, y: 300), using: .evenOdd))
        XCTAssertFalse(open.contains(CGPoint(x: 528, y: 345), using: .evenOdd))
        XCTAssertTrue(closed.contains(CGPoint(x: 528, y: 345), using: .evenOdd))
        XCTAssertTrue(DinosaurMark.eyeOpenness(at: 2.92) <= 0.081)
        XCTAssertEqual(DinosaurMark.eyeOpenness(at: 1), 1)
    }
    func testDinosaurMarkFitsItsIconBounds() {
        let rect = CGRect(x: 10, y: 20, width: 40, height: 24)
        let bounds = DinosaurMark.path(in: rect).boundingBoxOfPath
        XCTAssertTrue(bounds.minX >= rect.minX && bounds.maxX <= rect.maxX)
        XCTAssertTrue(bounds.minY >= rect.minY && bounds.maxY <= rect.maxY)
        for step in 0..<100 { XCTAssertTrue(abs(DinosaurMark.tilt(at: Double(step) / 10)) <= 1.8) }
    }
    func testLegalAgreementRequiresApprovedCurrentPublicVersion() {
        var metadata = ReleaseMetadata()
        XCTAssertFalse(metadata.requiresAcceptance(savedVersion: nil))
        metadata.publicRelease = true
        XCTAssertTrue(metadata.requiresAcceptance(savedVersion: metadata.legalVersion))
        metadata.legalReviewApproved = true
        XCTAssertTrue(metadata.requiresAcceptance(savedVersion: nil))
        XCTAssertTrue(metadata.requiresAcceptance(savedVersion: "old"))
        XCTAssertFalse(metadata.requiresAcceptance(savedVersion: metadata.legalVersion))
    }
    private func metFixture() throws -> Data {
        let times = ["2026-11-19T00:00:00Z", "2026-11-19T01:00:00Z", "2026-11-20T00:00:00Z", "2026-11-21T00:00:00Z", "2026-11-22T00:00:00Z", "2026-11-23T00:00:00Z"]
        let records: [[String: Any]] = times.enumerated().map { index, timestamp in
            ["time": timestamp, "data": ["instant": ["details": ["air_temperature": 20 + Double(index), "relative_humidity": 65, "wind_speed": 2.5]], "next_1_hours": ["summary": ["symbol_code": "clearsky_night"], "details": index == 1 ? [:] : ["precipitation_amount": 0.2]], "next_6_hours": ["summary": ["symbol_code": "rain"], "details": ["precipitation_amount": 3.0]]]]
        }
        return try JSONSerialization.data(withJSONObject: ["properties": ["meta": ["updated_at": "2026-11-18T23:30:00Z", "units": ["air_temperature": "celsius", "relative_humidity": "%", "wind_speed": "m/s", "precipitation_amount": "mm"]], "timeseries": records]])
    }
    func testMETForecastUsesRealUnitsAndDoesNotInventMissingValues() throws {
        let now = ISO8601DateFormatter().date(from: "2026-11-19T00:30:00Z")!
        let location = WeatherLocation(id: 1, name: "Test", latitude: 0, longitude: 0)
        let forecast = try MetNorwayForecast.decode(metFixture(), location: location, timeZoneIdentifier: "UTC", now: now)
        XCTAssertEqual(forecast.provider, "metNorway")
        XCTAssertEqual(forecast.current.wind_speed_10m, 9)
        XCTAssertNil(forecast.current.apparent_temperature)
        XCTAssertNil(forecast.hourly.precipitation_probability)
        XCTAssertEqual(forecast.hourly.precipitation_amount?[1], 3)
        XCTAssertEqual(forecast.hourly.precipitation_period_hours?[1], 6)
        XCTAssertEqual(forecast.daily.time.count, 5)
        XCTAssertEqual(forecast.daily.temperature_2m_min[0], 20)
        XCTAssertEqual(forecast.daily.temperature_2m_max[0], 21)
        XCTAssertEqual(forecast.attribution?.serviceName, "MET Norway")
    }
    func testMETForecastHonorsSelectedTimeZoneAndConditionSymbols() throws {
        let now = ISO8601DateFormatter().date(from: "2026-11-19T00:30:00Z")!
        let forecast = try MetNorwayForecast.decode(metFixture(), location: WeatherLocation(id: 1, name: "Test", latitude: 12, longitude: 80), timeZoneIdentifier: "Asia/Kolkata", now: now)
        XCTAssertEqual(forecast.current.time, "2026-11-19T05:30")
        XCTAssertEqual(forecast.current.is_day, 0)
        XCTAssertEqual(MetNorwayForecast.conditionCode("heavysnowandthunder_night"), 95)
        XCTAssertEqual(MetNorwayForecast.conditionCode("rainshowers_day"), 61)
        XCTAssertEqual(MetNorwayForecast.conditionCode("sleet"), 73)
        XCTAssertEqual(MetNorwayForecast.conditionCode("unknown"), -1)
    }
    func testWeatherCachePolicyHonorsExpiryAndLongRetryAfter() {
        let now = ISO8601DateFormatter().date(from: "2026-11-19T12:00:00Z")!
        XCTAssertEqual(WeatherHTTPPolicy.expiration("Thu, 19 Nov 2026 13:00:00 GMT", now: now), now.addingTimeInterval(3600))
        XCTAssertEqual(WeatherHTTPPolicy.retryDate("172800", now: now), now.addingTimeInterval(172800))
        XCTAssertTrue(WeatherHTTPPolicy.expiration(nil, now: now) > now)
    }
    func testWeatherIdentifiersAndSolarFallbackAreStable() {
        XCTAssertEqual(WeatherLocation.stableIdentifier(latitude: 12.7, longitude: 80), WeatherLocation.stableIdentifier(latitude: 12.7, longitude: 80))
        XCTAssertNil(WeatherLocation.stableIdentifier(latitude: 91, longitude: 80))
        XCTAssertNil(WeatherLocation.stableIdentifier(latitude: .nan, longitude: 80))
        let midnight = ISO8601DateFormatter().date(from: "2026-03-20T00:00:00Z")!
        XCTAssertFalse(MetNorwayForecast.isDaylight(at: midnight, latitude: 0, longitude: 0))
        XCTAssertTrue(MetNorwayForecast.isDaylight(at: midnight, latitude: 0, longitude: 180))
    }
    func testAccentColorRoundTripsAndClampsComponents() throws {
        let color = AccentColor(red: 0.2, green: 0.7, blue: 0.95)
        let decoded = try JSONDecoder().decode(AccentColor.self, from: JSONEncoder().encode(color))
        XCTAssertEqual(decoded, color)
        XCTAssertEqual(AccentColor.hotRed.hexString, "#FF3150")
        XCTAssertEqual(AccentColor(red: -2, green: 5, blue: .nan).hexString, "#00FF00")
        XCTAssertEqual(AccentColor(hex: 0x123ABC).hexString, "#123ABC")
    }
    func testInvalidAccentColorsAreRejected() {
        for json in ["null", "42", "\"red\"", "\"#GG0000\"", "\"#FFF\"", "\"#1234567\"", "\"#ＦＦＦＦＦＦ\""] {
            XCTAssertNil(try? JSONDecoder().decode(AccentColor.self, from: Data(json.utf8)))
        }
    }
    func testPresetAccentsRemainReadableInBothAppearances() {
        for preset in AccentPreset.allCases {
            for surface in [AccentColor(hex: 0x171717), AccentColor(hex: 0xE5E5E5)] {
                let adjusted = preset.color.readable(on: surface)
                XCTAssertTrue(adjusted.contrast(with: surface) >= 4.5)
                XCTAssertTrue(adjusted.contrast(with: adjusted.foreground) >= 4.5)
            }
        }
        XCTAssertEqual(Set(AccentPreset.allCases.map { $0.color.hexString }).count, 7)
    }
    func testExtremeCustomAccentsAreReadableWithoutChangingSavedChoice() {
        for selection in [AccentColor.black, .white, AccentColor(hex: 0xFFFF00), AccentColor(hex: 0x999999)] {
            for surface in [AccentColor(hex: 0x171717), AccentColor(hex: 0xE5E5E5)] {
                let adjusted = selection.readable(on: surface)
                XCTAssertTrue(adjusted.contrast(with: surface) >= 4.5)
                XCTAssertTrue(adjusted.contrast(with: adjusted.foreground) >= 4.5)
            }
        }
        XCTAssertEqual(AccentColor.hotRed.readable(on: .black), .hotRed)
    }
    func testSystemMediaSupportsBrowserAndLivePlayback() throws {
        let data = Data("""
        {"title":"Live broadcast","playing":false,"bundleIdentifier":"org.mozilla.plugincontainer","parentApplicationBundleIdentifier":"app.zen-browser.zen","elapsedTime":-4,"duration":0}
        """.utf8)
        let snapshot = try JSONDecoder().decode(SystemMediaSnapshot.self, from: data)
        let track = snapshot.track(sourceName: "Zen")
        XCTAssertEqual(snapshot.applicationIdentifier, "app.zen-browser.zen")
        XCTAssertEqual(track?.author, "Zen")
        XCTAssertEqual(track?.position, 0)
        XCTAssertEqual(track?.paused, true)
        XCTAssertNil(track?.duration)
    }
    func testSystemMediaHandlesEmptyAndEndedSources() throws {
        let empty = try JSONDecoder().decode(SystemMediaSnapshot?.self, from: Data("null".utf8))
        XCTAssertNil(empty)
        let untitled = try JSONDecoder().decode(SystemMediaSnapshot.self, from: Data("{\"title\":\" \",\"playing\":false}".utf8))
        XCTAssertNil(untitled.track(sourceName: "Player"))
        let ended = try JSONDecoder().decode(SystemMediaSnapshot.self, from: Data("{\"title\":\"Track\",\"playing\":false,\"elapsedTime\":150,\"duration\":100}".utf8))
        XCTAssertEqual(ended.track(sourceName: "Player")?.position, 100)
    }
    func testHoverDoesNotResizeExpandedPanel() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let resting = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: true, hovering: false, hasClock: false)
        let hovered = IslandMetrics.make(screen: screen, visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: false, compactWidth: 220, expanded: true, hovering: true, hasClock: false)
        XCTAssertEqual(resting, hovered)
    }
}
