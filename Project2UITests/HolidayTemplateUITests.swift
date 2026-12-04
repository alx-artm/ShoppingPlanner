//
//  HolidayTemplateUITests.swift
//  Project2UITests
//
//  Spec 14 §10: the seasonal Holiday Gifts template. The window logic (dates,
//  boundaries) is unit-tested in ListTemplateTests; here only the screens. Full
//  set only (nightly), not smoke: a seasonal extra, not a main path.
//

import XCTest

final class HolidayTemplateUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The app with seed data, in English, not launched yet. `today` pins the day the
    /// template window sees (`-UITestsToday`, DEBUG only), so the test passes in any month.
    @MainActor
    private func configuredApp(today: String = "2026-12-15") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [Launch.uiTests, "-UITestsToday", today] + Launch.locale()
        return app
    }

    /// HT-06: in season, "+" → From Template shows Holiday Gifts first with its groups; picking it
    /// opens List Info prefilled (name, snowflake on green); ✓ makes a list with 5 empty groups.
    @MainActor
    func testHolidayGiftsIsFirstInSeasonAndCreatesItsGroups() {
        let app = configuredApp()
        app.launch()
        var home = HomeScreen(app: app).waitUntilShown()

        let picker = home.openTemplatesFromMenu()
        let firstRow = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "templates.row."))
            .firstMatch
        firstRow.waitToAppear()
        XCTAssertEqual(firstRow.identifier, "templates.row.holidayGifts", "first in season (D11 = A)")
        picker.row("holidayGifts").waitForLabel(containing: "Mom, Dad, Kids, Friends, Table & Decor")

        let info = picker.pick("holidayGifts")
        XCTAssertEqual(info.nameField.value as? String, "Holiday Gifts")
        info.color("green").waitForSelected(true)
        let snowflake = info.symbol("snowflake")
        if !snowflake.waitForExistence(timeout: 2) { info.form.swipeUp() } // last in the grid
        snowflake.waitForSelected(true)
        home = info.done()

        let list = home.open(row: "Holiday Gifts")
        var previousY = -CGFloat.infinity
        for group in ["Mom", "Dad", "Kids", "Friends", "Table & Decor"] {
            let header = list.groupHeader(group).waitToAppear()
            XCTAssertGreaterThan(header.frame.minY, previousY, "\(group) is in template order")
            previousY = header.frame.minY
        }
        XCTAssertFalse(list.summary.exists, "the groups are empty: nothing planned yet")
    }

    /// HT-12: the In-App Event link, first as a cold launch, then from the background. Both times
    /// Home with no list open (RS-01) and List Info over it, prefilled from Holiday Gifts; ✕ creates
    /// nothing. Out of season on purpose: the link works on any day (HT-11).
    @MainActor
    func testEventLinkOpensListInfoOverHome() throws {
        let link = try XCTUnwrap(URL(string: "sumwise://template/holidayGifts"))
        let app = configuredApp(today: "2027-07-01")

        app.open(link) // cold launch, with the launch arguments above
        var home = checkListInfoFromLinkThenCancel(app)

        XCUIDevice.shared.press(.home)
        app.open(link) // the process is alive, Home was in front
        home = checkListInfoFromLinkThenCancel(app)
        XCTAssertFalse(home.row("Holiday Gifts").exists, "✕ created nothing")
    }

    @MainActor
    private func checkListInfoFromLinkThenCancel(_ app: XCUIApplication,
                                                 file: StaticString = #filePath,
                                                 line: UInt = #line) -> HomeScreen {
        let info = ListInfoScreen(app: app).waitUntilShown(file: file, line: line)
        XCTAssertEqual(info.nameField.value as? String, "Holiday Gifts", file: file, line: line)
        info.color("green").waitForSelected(true, file: file, line: line)
        info.doneButton.waitToAppear(file: file, line: line)
        XCTAssertTrue(info.doneButton.isEnabled, "create mode, ready to save", file: file, line: line)

        let home = info.cancel()
        home.row("Eva").waitToAppear(file: file, line: line) // seed data: the launch arguments applied
        XCTAssertFalse(home.row("Holiday Gifts").exists, "✕ created nothing", file: file, line: line)
        XCTAssertFalse(app.navigationBars["Eva"].exists, "no list is open (RS-01)", file: file, line: line)
        return home
    }
}
