//
//  SearchUITests.swift
//  Project2UITests
//
//  Spec 16 (search) on the seed data (en_US). The matching, ranking and sections are unit
//  tests (SearchMatcherTests, SearchResultsTests); here only what a screen shows: typing in
//  Home's field gives result rows, and a tap opens the right list (SR-12, SR-25).
//  Runs on iPhone and iPad (the results stay in the sidebar, SR-26).
//

import UIKit
import XCTest

final class SearchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Smoke. SR-12, SR-19, SR-25, SR-26: "sunglasses" finds Alex's Sunglasses in the Items
    /// section; a tap opens Alex (not the item card) with the row on screen. On iPad the results
    /// stay in the sidebar next to the list.
    /// S-3 (SR-70, SR-72, SR-74, SR-78): the result's checkbox ticks the item and unticks it,
    /// the row stays and the query and focus stay; Victoria (seeded archived) has the same item
    /// in "In Archive", with no checkbox.
    @MainActor
    func testHomeSearchItemOpensListAndHighlightsRow() {
        let app = Launch.app(archivedLists: ["Victoria"])
        let home = HomeScreen(app: app).waitUntilShown()

        home.search("sunglasses")
        XCTAssertEqual(home.searchField.placeholderValue, "Search Lists and Items", "SR-19")
        home.searchItemsSection.waitToAppear()
        let result = home.itemResult("Sunglasses", inList: "Alex").waitToAppear()

        // SR-78: the archived result is listed, without a checkbox.
        home.itemResult("Sunglasses", inList: "Victoria").waitToAppear()
        let checkboxes = home.itemCheckboxes("Sunglasses")
        XCTAssertEqual(checkboxes.count, 1, "SR-70, SR-78: only the active result has a checkbox")
        let checkbox = checkboxes.firstMatch
        XCTAssertEqual(checkbox.value as? String, "Not bought")

        // SR-70, SR-72, SR-74: ticked in place; nothing opens, the query and focus stay.
        let resultTop = result.frame.minY
        checkbox.tap()
        checkbox.waitForValue("Bought") // SR-70
        XCTAssertTrue(result.exists, "SR-72: the bought row stays in the results")
        XCTAssertEqual((result.value as? String)?.contains("Bought"), true, "SR-72: bought style")
        XCTAssertEqual(result.frame.minY, resultTop, accuracy: 1, "SR-73: the row doesn't move")
        XCTAssertFalse(app.navigationBars["Alex"].exists, "SR-70: the list doesn't open")
        XCTAssertEqual(home.searchField.value as? String, "sunglasses", "SR-74: the query stays")
        XCTAssertTrue(home.searchField.value(forKey: "hasKeyboardFocus") as? Bool ?? false,
                      "SR-74: the field keeps the focus")
        // The undo is another tap (SR-72).
        checkbox.tap()
        checkbox.waitForValue("Not bought") // SR-72

        result.tap()
        app.navigationBars["Alex"].waitToAppear()
        let list = ListDetailScreen(app: app)
        let row = list.itemRow("Sunglasses").waitToAppear()
        XCTAssertFalse(app.buttons["itemEdit.doneButton"].exists, "D-1: the item card does not open")
        // SR-22: the row is revealed where it can be seen, not under the summary bar.
        XCTAssertTrue(row.isHittable, "SR-22")
        if list.summary.exists {
            XCTAssertLessThanOrEqual(row.frame.maxY, list.summary.frame.minY + 1, "SR-22")
        }

        if isPad {
            XCTAssertTrue(result.exists, "SR-26: the results stay in the sidebar")
        }
    }

    /// Full. SR-21: a group result opens the list with that group's header at the top, just
    /// under the navigation bar, as after "Add Group". The group is in the middle of a long
    /// list (seeded), so the screen must scroll for it.
    @MainActor
    func testHomeSearchGroupPutsHeaderAtTop() {
        let app = Launch.app(alexExtraGroups: Self.extraGroups)
        let home = HomeScreen(app: app).waitUntilShown()

        home.search("office")
        home.searchGroupsSection.waitToAppear()
        home.groupResult("Office", inList: "Alex").waitToAppear().tap()

        let navigationBar = app.navigationBars["Alex"].waitToAppear()
        let list = ListDetailScreen(app: app)
        let header = list.groupHeader("Office").waitToAppear()
        // The push and the scroll animate; wait for the header to settle under the bar. The gap
        // is the section spacing and the header's own top inset (LD-30), about 16 pt.
        let atTop = NSPredicate { _, _ in
            let gap = header.frame.minY - navigationBar.frame.maxY
            return gap >= -2 && gap <= 24
        }
        let settled = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: atTop, object: nil)], timeout: 5)
        XCTAssertEqual(settled, .completed,
                       "SR-21: header at \(header.frame.minY), bar ends at \(navigationBar.frame.maxY)")
        // The group before it has scrolled up out of sight.
        XCTAssertFalse(list.groupHeader("Hall").isHittable, "SR-21: Office is the first group on screen")
    }

    /// Enough empty groups after Alex's own that "Office" can't be shown without scrolling.
    private static let extraGroups = ["Garage", "Hall", "Office", "Pantry", "Studio", "Yard",
                                      "Attic", "Cellar", "Porch", "Shed", "Balcony", "Loft"]
}
