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

    /// Smoke. SR-12, SR-19, SR-25, SR-26: "scoot" finds Eva's Scooter in the Items section; a tap
    /// opens Eva (not the item card) with the row on screen. On iPad the results stay in the
    /// sidebar next to the list.
    @MainActor
    func testHomeSearchItemOpensListAndHighlightsRow() {
        let app = Launch.app()
        let home = HomeScreen(app: app).waitUntilShown()

        home.search("scoot")
        XCTAssertEqual(home.searchField.placeholderValue, "Search Lists and Items", "SR-19")
        home.searchItemsSection.waitToAppear()
        let result = home.itemResult("Scooter").waitToAppear()

        result.tap()
        app.navigationBars["Eva"].waitToAppear()
        ListDetailScreen(app: app).itemRow("Scooter").waitToAppear()
        XCTAssertFalse(app.buttons["itemEdit.doneButton"].exists, "D-1: the item card does not open")

        if isPad {
            XCTAssertTrue(home.itemResult("Scooter").exists, "SR-26: the results stay in the sidebar")
        }
    }
}
