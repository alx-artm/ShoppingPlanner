//
//  SettingsUITests.swift
//  Project2UITests
//
//  Spec 07 end to end: pick the main currency in Settings (SC-03), a new list
//  uses it (SC-05), existing lists keep theirs (SC-06), and amounts are
//  formatted by MoneyFormat (SC-08). Launched in en_US with the seed data, so
//  the main currency starts as USD.
//

import XCTest

final class SettingsUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// SC-03 / SC-05 / SC-06 / SC-08.
    @MainActor
    func testPickEuroThenNewListUsesEuroAndSeedListsKeepTheirCurrency() {
        let app = Launch.app()
        let start = HomeScreen(app: app).waitUntilShown()

        // Settings shows the locale default (SC-01: en_US → USD).
        var settings = start.openSettings()
        settings.mainCurrency.waitForLabel(containing: "USD")

        // Picker: the current choice is checked; search "eur" → Euro → back.
        let picker = settings.openCurrencyPicker()
        picker.row("USD").waitForSelected(true)
        picker.search("eur")
        picker.row("USD").waitToDisappear()   // filtered out
        XCTAssertTrue(picker.row("EUR").label.contains("Euro"), "row: \(picker.row("EUR").label)")
        settings = picker.select("EUR")
        settings.mainCurrency.waitForLabel(containing: "EUR")
        settings.mainCurrency.waitForLabel(containing: "€")

        // SC-05: a new list is in euros. It has no prices yet, so Home shows "—"
        // (HM-06; VoiceOver reads it as "No prices yet"). The euro amounts below prove the currency.
        let home = settings.close()
        home.createList(named: "Trip")
        home.rowToBuy("Trip").waitForLabel("No prices yet")

        let trip = home.open(row: "Trip")
        trip.addGroup(named: "Food")
        // Whole-number price: typing "12.5" into the decimal pad is flaky (see BUG-26).
        trip.addItem(named: "Cake", price: "12", quantity: 2, to: "Food")
        trip.itemTotal("Cake").waitForLabel("€24")
        trip.total.waitForLabel("€24")
        trip.goBack().rowToBuy("Trip").waitForLabel("€24")

        // SC-06: seed lists keep their own currency.
        home.cardToBuy("Alex").waitForLabel("$340")
        home.rowToBuy("Eva").waitForLabel("$180")
        home.rowToBuy("Victoria").waitForLabel("€315")
        let eva = home.open(row: "Eva")
        eva.total.waitForLabel("$180")
    }

    /// BUG-32 / SC-11: the open Settings sheet follows each Appearance choice at once,
    /// "Match device" included (it used to stay one choice behind). Checked by the colour of
    /// the sheet's own pixels, so it works whether the simulator is in light or dark mode.
    /// Full set only (nightly). Ends on "Match device": the choice is kept in UserDefaults.
    @MainActor
    func testAppearanceAppliesToOpenSheetAtOnce() {
        let app = Launch.app()
        let settings = HomeScreen(app: app).waitUntilShown().openSettings()
        let picker = settings.appearancePicker.waitToAppear()
        // A run that failed half-way may have left another choice behind.
        app.buttons["Match device"].waitAndTap()
        Thread.sleep(forTimeInterval: 1)
        let device = sheetBrightness(app, picker)

        app.buttons["Dark"].waitAndTap()
        XCTAssertTrue(waitForBrightness(app, picker) { $0 < 0.35 }, "Dark: the sheet turns dark")
        app.buttons["Light"].waitAndTap()
        XCTAssertTrue(waitForBrightness(app, picker) { $0 > 0.75 }, "Light: the sheet turns light")
        app.buttons["Match device"].waitAndTap()
        XCTAssertTrue(waitForBrightness(app, picker) { abs($0 - device) < 0.1 },
                      "Match device: the sheet is back to the device's appearance (\(device))")
    }

    /// Brightness (0…1) of a background pixel of the Appearance section, right under its top edge.
    @MainActor
    private func sheetBrightness(_ app: XCUIApplication, _ picker: XCUIElement) -> CGFloat {
        let frame = picker.frame
        let image = XCUIScreen.main.screenshot().image
        guard let cgImage = image.cgImage else { return -1 }
        let scale = image.scale
        let x = Int((frame.maxX - 70) * scale), y = Int((frame.minY + 3) * scale)
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        context.draw(cgImage, in: CGRect(x: -x, y: y - cgImage.height + 1, width: cgImage.width, height: cgImage.height))
        return (CGFloat(pixel[0]) + CGFloat(pixel[1]) + CGFloat(pixel[2])) / (3 * 255)
    }

    /// Polls the brightness for a few seconds: the switch animates.
    @MainActor
    private func waitForBrightness(_ app: XCUIApplication, _ picker: XCUIElement,
                                   _ condition: (CGFloat) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if condition(sheetBrightness(app, picker)) { return true }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return false
    }

    /// Spec 07 "Layout": the General / iCloud / About rows exist; SC-03 search by symbol.
    @MainActor
    func testSettingsRowsAndPickerSearchBySymbol() {
        let app = Launch.app()
        let settings = HomeScreen(app: app).waitUntilShown().openSettings()

        settings.appearancePicker.waitToAppear()
        settings.icloudStatus.waitToAppear()
        settings.version.waitToAppear()
        // Spec 12 TJ-01 / TJ-28: without -UITestsTipJar the Tip Jar row doesn't exist.
        XCTAssertFalse(settings.tipJarRow.exists, "the Tip Jar is hidden behind its flag")

        // SC-03: "€" finds EUR, and a query without results hides every row.
        let picker = settings.openCurrencyPicker()
        picker.search("€")
        picker.row("EUR").waitToAppear()
        picker.row("JPY").waitToDisappear()
        picker.searchField.typeText("qwerty")
        picker.row("EUR").waitToDisappear()
    }

    /// Spec 13 AS-12: About has Privacy Policy, Support and Rate on App Store next to the version.
    /// Not tapped: they leave the app for Safari (the URLs are unit-tested in AppLinksTests).
    /// Full set only (nightly): a static section, not a main path, nothing a PR is likely to break.
    @MainActor
    func testAboutShowsPrivacyAndSupportLinks() {
        let app = Launch.app()
        let settings = HomeScreen(app: app).waitUntilShown().openSettings()

        settings.supportLink.scrollIntoViewLazily(within: app.collectionViews.firstMatch)
        settings.privacyLink.waitToBeHittable()
        settings.version.waitToAppear()
        // AppLinks.appStoreID is set (App Store Connect record), so the Rate row is shown.
        XCTAssertTrue(settings.rateLink.exists, "Rate on App Store shows once the app ID is set")
    }
}
