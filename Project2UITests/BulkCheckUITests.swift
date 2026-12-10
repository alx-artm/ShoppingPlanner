//
//  BulkCheckUITests.swift
//  Project2UITests
//
//  Spec 17 (bulk check-off), BC-14: group ⋯ → Mark All Bought and the toast's Undo, on the
//  seed data (en_US). Which items change, their dates, order and totals are unit-tested
//  (BulkCheckTests); here only what the screen shows. Full set only (nightly), not smoke.
//

import XCTest

final class BulkCheckUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Full. BC-14: Alex's Vacation has Sunglasses, Swimsuit and Flip-flops (bought). Mark All
    /// Bought ticks the other two, updates the summary and says "2 items marked bought"; Undo
    /// brings back the previous state of every row. Then the group offers it again.
    @MainActor
    func testGroupMarkAllBoughtAndUndo() throws {
        let app = Launch.app(longUndoToast: true)
        let alex = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        alex.checkbox("Sunglasses").waitForValue("Not bought")
        alex.total.waitForLabel("$340")

        alex.groupMenuAction("Vacation", "markAllBought")

        for item in ["Sunglasses", "Swimsuit", "Flip-flops"] {
            alex.checkbox(item).waitForValue("Bought")
        }
        alex.total.waitForLabel("$225")
        let toast = app.descendants(matching: .any)["bulkCheckToast"].firstMatch
        toast.waitToAppear()
        XCTAssertTrue(toast.staticTexts["2 items marked bought"].exists, "BC-14 toast text")

        app.buttons["bulkCheckToast.undoButton"].waitAndTap()
        toast.waitToDisappear()
        alex.checkbox("Sunglasses").waitForValue("Not bought")
        alex.checkbox("Swimsuit").waitForValue("Not bought")
        alex.checkbox("Flip-flops").waitForValue("Bought")
        alex.total.waitForLabel("$340")

        // The group has a not-bought item again, so ⋯ offers Mark All Bought, not Uncheck All.
        alex.groupMenu("Vacation").waitAndTap()
        app.buttons["group.menu.markAllBought"].waitToAppear()
        XCTAssertFalse(app.buttons["group.menu.uncheckAll"].exists, "BC-11")
    }
}
