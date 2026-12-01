//
//  AppStoreScreenshotsUITests.swift
//  Project2UITests
//
//  Not a test: the generator of the raw App Store screenshots (spec 13 §5, R-10). In no CI
//  list (M7.6; `NOT_IN_CI` in .github/scripts/check-ui-test-lists.rb). Run it by hand with
//  `scripts/capture-screenshots`, which sets the status bar (9:41), runs this class on the
//  iPhone 17 Pro Max and iPad Pro 13-inch (M5) simulators and copies the attachments to
//  `AppStore/screenshots/raw/<locale>/<device>/`. `scripts/frame-screenshots` then adds the
//  background, the device frame and the headline.
//
//  Data: `-UITestsDemoData` (`DemoData`, §5.4) in the launch language. The product pictures
//  are this bundle's `DemoPictures/*.png` (drawn by us, `scripts/render-demo-pictures`); the
//  app reads them from the folder named by `-UITestsDemoPictures`. No network: link previews
//  are stored in the seed, and the stub fetcher answers anything else.
//
//  Frames (§5.2, §5.3): iPhone S1–S6, iPad P1–P3. Each is an attachment named
//  "<locale>_<device>_<frame>", kept even when the run passes.
//

import XCTest

final class AppStoreScreenshotsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testEnglish() {
        capture(.english)
    }

    @MainActor
    func testRussian() {
        capture(.russian)
    }

    // MARK: - Frames

    /// The demo data's names in one language (`DemoData` in the app).
    struct Language {
        let locale: String
        let language: String
        let region: String
        let gifts: String
        let renovation: String
        let trip: String
        let daypack: String
        let earbuds: String

        static let english = Language(locale: "en-US", language: "en", region: "en_US",
                                      gifts: "Christmas Gifts", renovation: "Kitchen Renovation",
                                      trip: "Trip to Lisbon", daypack: "Daypack",
                                      earbuds: "Wireless earbuds")
        static let russian = Language(locale: "ru", language: "ru", region: "ru_RU",
                                      gifts: "Подарки на Новый год", renovation: "Ремонт кухни",
                                      trip: "Поездка в Лиссабон", daypack: "Городской рюкзак",
                                      earbuds: "Беспроводные наушники")
    }

    @MainActor
    private func capture(_ language: Language) {
        XCUIDevice.shared.orientation = .portrait
        if UIDevice.current.userInterfaceIdiom == .pad {
            captureIPad(language)
        } else {
            captureIPhone(language)
        }
    }

    @MainActor
    private func captureIPhone(_ language: Language) {
        let device = "iphone-6-9"
        var app = launch(language)
        let home = HomeScreen(app: app).waitUntilShown()
        home.card(language.trip).waitToAppear()
        // Home as it opens, scrolled to the top: large title and the "Pinned" header (VP-02).
        snap(app, language, device, "S1")

        let gifts = home.open(card: language.gifts)
        gifts.summary.waitToAppear()
        // Nothing of the list under the glass summary bar (VP-04).
        scrollToEnd(app)
        snap(app, language, device, "S2")
        _ = gifts.goBack()

        let renovation = home.open(card: language.renovation)
        renovation.mustHaves.waitToAppear()
        scrollToEnd(app)
        snap(app, language, device, "S4")
        _ = renovation.goBack()

        // S5: an item under 1,000 in euros in both languages, so the price field ("65.00",
        // not grouped while editing) and the total ("€65") don't disagree.
        let item = home.open(card: language.trip).openItem(language.daypack)
        // The sheet opens at half height: pull it up so the link's picture card shows.
        let grabber = item.nameField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3))
        grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        snap(app, language, device, "S5")
        app.terminate()

        // S3: the Share composer over a product page (`-UITestsShareComposer demo`).
        app = launch(language, shareComposer: true)
        app.buttons["share.saveButton"].firstMatch.waitToAppear()
        let listPicker = app.buttons["share.listPicker"].firstMatch
        XCTAssertTrue(listPicker.label.contains(language.renovation), listPicker.label)
        app.textFields["share.priceField"].firstMatch.waitForNonEmptyValue()
        snap(app, language, device, "S3")
        app.terminate()

        app = launch(language, dark: true)
        let trip = HomeScreen(app: app).waitUntilShown().open(card: language.trip)
        trip.purchaseBar.waitToAppear()
        scrollToEnd(app)
        snap(app, language, device, "S6")
        app.terminate()
    }

    @MainActor
    private func captureIPad(_ language: Language) {
        let device = "ipad-13"
        var app = launch(language)
        let home = HomeScreen(app: app).waitUntilShown()
        home.open(card: language.renovation).mustHaves.waitToAppear()
        // The detail column, to its end: nothing under the summary bar (VP-04).
        scrollToEnd(app, x: 0.7)
        snap(app, language, device, "P1")

        let item = home.open(card: language.gifts).openItem(language.earbuds)
        // The form sheet ends at the top of the link card: scroll it so the picture shows whole.
        let start = item.form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -260)),
                    withVelocity: .slow, thenHoldForDuration: 0.5)
        snap(app, language, device, "P2")
        app.terminate()

        app = launch(language, dark: true)
        HomeScreen(app: app).waitUntilShown().open(card: language.trip).purchaseBar.waitToAppear()
        // "Wide window": the list alone, without the sidebar.
        // "Wide window": the list alone. The sidebar button has no identifier, only a localized
        // label, so find it by its place: the empty-identifier button at the sidebar's top right.
        let homeSettings = app.buttons["home.settingsButton"].firstMatch.waitToAppear()
        let toggle = app.buttons.matching(NSPredicate(format: "identifier == ''")).allElementsBoundByIndex
            .filter { abs($0.frame.midY - homeSettings.frame.midY) < 10 && $0.frame.minX > homeSettings.frame.maxX }
            .max { $0.frame.minX < $1.frame.minX }
        XCTAssertNotNil(toggle, "the Hide Sidebar button")
        toggle?.tap()
        homeSettings.waitToDisappear()
        snap(app, language, device, "P3")
        app.terminate()
    }

    // MARK: - Helpers

    @MainActor
    /// `dark`: the app's own Appearance setting (`@AppStorage("selectedTheme")`), set for this
    /// launch only through the arguments domain.
    private func launch(_ language: Language, shareComposer: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [Launch.uiTests, "-UITestsDemoData", "-UITestsLinkPreview", "stub"]
        if let pictures = Bundle(for: Self.self).url(forResource: "side-table", withExtension: "png") {
            arguments += ["-UITestsDemoPictures", pictures.deletingLastPathComponent().path]
        } else {
            XCTFail("DemoPictures are missing from the UI test bundle")
        }
        if shareComposer { arguments += ["-UITestsShareComposer", "demo"] }
        arguments += ["-selectedTheme", dark ? "dark" : "light"]
        arguments += Launch.locale(language: language.language, region: language.region)
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// Scrolls the list at `x` (normalized; the detail column on iPad) to its end, so only the
    /// space after the last row is under the glass summary bar.
    @MainActor
    private func scrollToEnd(_ app: XCUIApplication, x: CGFloat = 0.5) {
        for _ in 0..<3 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -600)),
                        withVelocity: .fast, thenHoldForDuration: 0)
        }
        // Let the scroll's momentum and bounce finish.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
    }

    /// Waits for animations and pictures to settle, then keeps the screen as an attachment.
    @MainActor
    private func snap(_ app: XCUIApplication, _ language: Language, _ device: String, _ frame: String) {
        // A screenshot, not a check: the only thing left to wait for is the end of the
        // transition and the pictures' fade-in, which no element reports.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(language.locale)_\(device)_\(frame)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElement {
    /// The composer prefilled the price from the page (SE-07).
    @MainActor
    func waitForNonEmptyValue(timeout: TimeInterval = uiTimeout) {
        waitToAppear()
        let filled = NSPredicate { element, _ in
            guard let value = (element as? XCUIElement)?.value as? String else { return false }
            return !value.isEmpty && value != (element as? XCUIElement)?.placeholderValue
        }
        let expectation = XCTNSPredicateExpectation(predicate: filled, object: self)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, "price is prefilled")
    }
}
