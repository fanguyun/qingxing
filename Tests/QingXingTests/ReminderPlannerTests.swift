import XCTest
import QingXingCore

final class ReminderPlannerTests: XCTestCase {
    private var calendar: Calendar!
    private var day: Date!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar = cal

        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 15
        day = cal.date(from: components)!
    }

    private func minutes(_ dates: [Date]) -> [String] {
        dates.map { date in
            let components = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", components.hour!, components.minute!)
        }
    }

    private func makeSettings(
        activeStart: String = "09:00",
        activeEnd: String = "18:00",
        interval: Int = 60,
        custom: [String] = [],
        lunchEnabled: Bool = false,
        lunchStart: String = "12:00",
        lunchEnd: String = "13:00"
    ) -> AppSettings {
        var settings = AppSettings.defaultSettings
        settings.activeStart = activeStart
        settings.activeEnd = activeEnd
        settings.intervalMinutes = interval
        settings.customTimes = custom
        settings.lunchEnabled = lunchEnabled
        settings.lunchStart = lunchStart
        settings.lunchEnd = lunchEnd
        return settings
    }

    func testFixedIntervalStepping() {
        let times = minutes(ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(interval: 60),
            calendar: calendar
        ))
        XCTAssertEqual(times, [
            "09:00", "10:00", "11:00", "12:00", "13:00",
            "14:00", "15:00", "16:00", "17:00"
        ])
    }

    func testLunchFiltering() {
        let times = minutes(ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(interval: 60, lunchEnabled: true, lunchStart: "12:00", lunchEnd: "13:00"),
            calendar: calendar
        ))
        XCTAssertFalse(times.contains("12:00"))
        XCTAssertTrue(times.contains("11:00"))
        XCTAssertTrue(times.contains("13:00"))
    }

    func testCustomPointsIncludedAndDeduped() {
        let times = minutes(ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(interval: 60, custom: ["10:00", "10:30"]),
            calendar: calendar
        ))
        XCTAssertEqual(times.filter { $0 == "10:00" }.count, 1)
        XCTAssertTrue(times.contains("10:30"))
    }

    func testOutOfWindowCustomFiltered() {
        let times = minutes(ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(custom: ["19:00"]),
            calendar: calendar
        ))
        XCTAssertFalse(times.contains("19:00"))
    }

    func testInvalidWindowYieldsEmpty() {
        let times = ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(activeStart: "18:00", activeEnd: "09:00"),
            calendar: calendar
        )
        XCTAssertTrue(times.isEmpty)
    }

    func testZeroIntervalYieldsOnlyCustom() {
        let times = minutes(ReminderPlanner.fireTimes(
            on: day,
            settings: makeSettings(interval: 0, custom: ["10:00"]),
            calendar: calendar
        ))
        XCTAssertEqual(times, ["10:00"])
    }

    func testNextFireTimeSkipsPast() {
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 15
        components.hour = 10
        components.minute = 5
        let now = calendar.date(from: components)!

        let next = ReminderPlanner.nextFireTime(
            now: now,
            settings: makeSettings(interval: 60),
            calendar: calendar
        )
        XCTAssertEqual(calendar.dateComponents([.hour, .minute], from: next!).hour, 11)
    }

    func testWeekdayFilteringSkipsInactiveDay() {
        // 2026-01-15 is Thursday (weekday == 5)
        var settings = makeSettings(interval: 60)
        settings.activeWeekdays = [2, 3, 4] // Mon-Wed only

        let times = ReminderPlanner.fireTimes(on: day, settings: settings, calendar: calendar)
        XCTAssertTrue(times.isEmpty)
        XCTAssertFalse(ReminderPlanner.isActiveWeekday(day, settings: settings, calendar: calendar))
    }

    func testSkipFirstAtStartStartsAfterOneInterval() {
        var settings = makeSettings(activeStart: "09:00", activeEnd: "12:00", interval: 60)
        settings.skipFirstAtStart = true

        let times = minutes(ReminderPlanner.fireTimes(on: day, settings: settings, calendar: calendar))
        XCTAssertEqual(times, ["10:00", "11:00"])
    }

    func testTemporaryPauseExpiresAutomatically() {
        let now = day.addingTimeInterval(10 * 3600)
        var settings = makeSettings(interval: 60)
        settings.pausedUntil = now.addingTimeInterval(1800)

        XCTAssertTrue(settings.isEffectivelyPaused(at: now))
        XCTAssertNil(ReminderPlanner.effectiveNextReminder(now: now, settings: settings, calendar: calendar))

        let afterExpiry = now.addingTimeInterval(1801)
        XCTAssertFalse(settings.isEffectivelyPaused(at: afterExpiry))
        let next = ReminderPlanner.effectiveNextReminder(now: afterExpiry, settings: settings, calendar: calendar)
        XCTAssertEqual(next?.kind, .regular)
    }

    func testSnoozeTakesPrecedenceOverLaterRegularReminder() {
        let now = day.addingTimeInterval(10 * 3600 + 5 * 60) // 10:05
        let snoozeUntil = now.addingTimeInterval(10 * 60) // 10:15
        let settings = makeSettings(interval: 60)

        let scheduled = ReminderPlanner.effectiveNextReminder(
            now: now,
            settings: settings,
            snoozeUntil: snoozeUntil,
            calendar: calendar
        )
        XCTAssertEqual(scheduled, ScheduledReminder(date: snoozeUntil, kind: .snooze))
    }

    func testCustomTimeIssuesAndSuggestion() {
        var settings = makeSettings(
            activeStart: "09:00",
            activeEnd: "18:00",
            interval: 60,
            custom: ["12:30", "19:00", "10:30", "10:30"],
            lunchEnabled: true,
            lunchStart: "12:00",
            lunchEnd: "13:30"
        )

        XCTAssertEqual(ReminderPlanner.customTimeIssue(at: 0, in: settings), .insideLunchBreak)
        XCTAssertEqual(ReminderPlanner.customTimeIssue(at: 1, in: settings), .outsideActiveWindow)
        XCTAssertEqual(ReminderPlanner.customTimeIssue(at: 2, in: settings), .duplicate)

        settings.customTimes = ["10:30"]
        let suggestion = ReminderPlanner.suggestedNextCustomTime(for: settings)
        XCTAssertNotEqual(suggestion, "10:30")
        XCTAssertEqual(suggestion, "15:30")
    }

    func testLegacySettingsJSONDecodesWithDefaults() throws {
        let legacyJSON = """
        {
          "activeStart": "09:30",
          "activeEnd": "18:30",
          "intervalMinutes": 45,
          "customTimes": ["11:15"],
          "lunchEnabled": true,
          "lunchStart": "12:00",
          "lunchEnd": "13:00",
          "snoozeMinutes": 15,
          "launchAtLogin": true,
          "isPaused": false,
          "themeID": "mint",
          "hasCompletedOnboarding": true
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.activeStart, "09:30")
        XCTAssertEqual(decoded.intervalMinutes, 45)
        XCTAssertEqual(decoded.activeWeekdays, Weekday.allValues)
        XCTAssertEqual(decoded.deliveryMode, .both)
        XCTAssertEqual(decoded.soundEnabled, true)
        XCTAssertEqual(decoded.breakDurationSeconds, 60)
        XCTAssertEqual(decoded.showCountdownInMenuBar, false)
        XCTAssertNil(decoded.pausedUntil)
    }
}
