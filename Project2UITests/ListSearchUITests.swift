//
//  ListSearchUITests.swift
//  Project2UITests
//
//  Spec 16 §7 (S-2): search inside an open list, on the seed data (en_US). Which groups and
//  items a query keeps is unit-tested (ListFilterTests); here only what the screen shows:
//  🔍 opens the field, the list is filtered without the adding rows and the summary bar, a
//  row still works, and Cancel brings back the whole list with its collapsed groups.
//  Full set only (nightly), iPhone (it skips itself on iPad).
//

import UIKit
import XCTest

final class ListSearchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Full. SR-31, SR-32, SR-34, SR-35, SR-36: Alex has Vacation and Birthday. With Birthday
    /// collapsed, "birth" shows Birthday expanded with all its items and hides Vacation, the
    /// "＋ New Item" rows and the summary bar. A ticked row stays. Cancel brings back Vacation,
    /// the summary bar, and Birthday collapsed again.
    @MainActor
    func testFilterAndCancelRestoresList() throws {
        // iPad shows no Cancel next to the field (it closes when it is empty and loses the
        // keyboard); the iPad behaviour and ⌘F are checked by hand (SR-59, Manual).
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Cancel is iPhone's (spec 16 §11 test 3)")
        let app = Launch.app()
        let list = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        list.itemRow("Appetizers").waitToAppear()
        list.groupHeader("Birthday").waitAndTap()
        list.itemRow("Appetizers").waitToDisappear()

        list.searchButton.waitAndTap()
        let field = list.searchField.waitToAppear()
        XCTAssertEqual(field.placeholderValue, "Search This List", "SR-58")
        field.typeText("birth")

        // SR-31 (D-7 A): the group's name matches, so all its items show, expanded (SR-32).
        list.itemRow("Appetizers").waitToAppear()
        XCTAssertTrue(list.itemRow("Country house rental").exists, "SR-31")
        list.groupHeader("Vacation").waitToDisappear()
        XCTAssertFalse(list.itemRow("Sunglasses").exists, "SR-30")
        // SR-34: no adding rows and no summary bar while filtering.
        XCTAssertFalse(list.addItemButton("Birthday").exists, "SR-34")
        XCTAssertFalse(list.addGroupRow.exists, "SR-34")
        XCTAssertFalse(list.summary.exists, "SR-34")

        // SR-35: a ticked row still matches, so it stays.
        list.checkbox("Appetizers").waitAndTap()
        list.checkbox("Appetizers").waitForValue("Bought")
        XCTAssertTrue(list.itemRow("Appetizers").exists, "SR-35")

        // SR-36: Cancel brings back the whole list; Birthday is collapsed again (SR-32).
        list.searchCancelButton.waitAndTap()
        list.groupHeader("Vacation").waitToAppear()
        list.itemRow("Sunglasses").waitToAppear()
        list.summary.waitToAppear()
        XCTAssertFalse(list.itemRow("Appetizers").exists, "SR-32: Birthday is collapsed again")
        XCTAssertTrue(list.searchButton.exists, "the 🔍 button is back")
    }
}
