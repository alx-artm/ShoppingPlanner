//
//  AppStoreScreenshotsUITests.swift
//  Project2UITests
//
//  Not a test: the generator of the raw App Store screenshots (spec 13 §5, R-10; the 1.1 set is
//  spec 18 §2). In no CI list (M7.6; `NOT_IN_CI` in .github/scripts/check-ui-test-lists.rb).
//  Run it by hand with `scripts/capture-screenshots`, which sets the status bar (9:41), runs
//  this class on the iPhone 17 Pro Max and iPad Pro 13-inch (M5) simulators and copies the
//  attachments to `AppStore/screenshots/raw/<locale>/<device>/`. `scripts/frame-screenshots`
//  then adds the background, the device frame, the headline, the subline and the callouts.
//
//  Data: `-UITestsDemoData` (`DemoData`, §5.4, spec 18 §2.3) in the launch language. The product
//  pictures are this bundle's `DemoPictures/*.png` (drawn by us, `scripts/render-demo-pictures`);
//  the app reads them from the folder named by `-UITestsDemoPictures`. No network: link previews
//  are stored in the seed, and the stub fetcher answers anything else.
//
//  Frames (spec 18 §2.4, §2.5): iPhone S1–S7, iPad P1–P4. Each is an attachment named
//  "<locale>_<device>_<frame>", kept even when the run passes. A frame with a callout (S1, S2,
//  S5) also gets "<locale>_<device>_<frame>-callout": the rect of the element to magnify, in
//  screenshot pixels.
//
//  Clean states (spec 18 §2.2.3): every list frame is taken as the screen opens, never after a
//  drag, so no row hides under the navigation bar behind a pinned group header ("ghost row").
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
        let groceries: String
        let daypack: String
        let earbuds: String
        /// S2: collapsed, so four people's headers fit above the summary bar (SM-05).
        let dad: String
        let emma: String
        /// S7: fully bought, collapsed.
        let accommodation: String
        /// P1, P2: fully bought, collapsed, so its header doesn't sit above the summary bar with
        /// its rows hidden under it (SM-08).
        let materials: String
        /// S4: typed mid-word in Russian, as people do (spec 18 §2.3).
        let milkQuery: String
        let milk: String
        /// P2.
        let sofaQuery: String
        let sofa: String

        static let english = Language(locale: "en-US", language: "en", region: "en_US",
                                      gifts: "Family Gifts", renovation: "Kitchen Renovation",
                                      trip: "Trip to Lisbon", groceries: "Weekly Groceries",
                                      daypack: "Daypack", earbuds: "Wireless earbuds",
                                      dad: "Dad", emma: "Emma", accommodation: "Accommodation",
                                      materials: "Materials",
                                      milkQuery: "milk", milk: "Milk",
                                      sofaQuery: "sofa", sofa: "Velvet sofa")
        static let russian = Language(locale: "ru", language: "ru", region: "ru_RU",
                                      gifts: "Подарки близким", renovation: "Ремонт кухни",
                                      trip: "Поездка в Лиссабон", groceries: "Продукты на неделю",
                                      daypack: "Городской рюкзак", earbuds: "Беспроводные наушники",
                                      dad: "Папа", emma: "Аня", accommodation: "Жильё",
                                      materials: "Материалы",
                                      milkQuery: "молок", milk: "Молоко",
                                      sofaQuery: "диван", sofa: "Бархатный диван")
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
        // S1, S2, S5, S6 without the archived list: on Home its Archive row would sit half under
        // the bottom search field (SM-04); none of these frames needs it.
        var app = launch(language, extra: ["-UITestsDemoDataNoArchive"])
        let home = HomeScreen(app: app).waitUntilShown()
        home.card(language.trip).waitToAppear()
        XCTAssertFalse(home.archiveRow.exists, "SM-04")
        // S1: Home as it opens, at the top: large title, the pinned tiles, All Lists.
        snap(app, language, device, "S1", callout: [home.card(language.renovation)])

        // S2, S5: the lists from the top. Never scrolled, so no rows are hidden under the nav
        // bar behind a pinned group header (the "ghost row", SM-05) and the first groups show.
        let gifts = home.open(card: language.gifts)
        gifts.summary.waitToAppear()
        // Three expanded groups don't fit above the summary bar (each has its "New Item" row):
        // Dad's and Emma's are collapsed to their headers, so Mom, Dad, Emma and Friends all show,
        // each with its total, and Mom's bought scarf keeps a ✓ in view.
        collapse(gifts, [language.dad, language.emma])
        // Callout: "$58 to spare of $600".
        snap(app, language, device, "S2", callout: [gifts.budget])
        _ = gifts.goBack()

        let renovation = home.open(card: language.renovation)
        renovation.mustHaves.waitToAppear()
        // Callout: "plan $280 over budget" and "★ Must-haves $2,470".
        snap(app, language, device, "S5", callout: [renovation.budget, renovation.mustHaves])
        _ = renovation.goBack()

        // S6: an item under 1,000 in euros in both languages, so the price field ("65.00",
        // not grouped while editing) and the total ("€65") don't disagree.
        let item = home.open(card: language.trip).openItem(language.daypack)
        // The sheet opens at half height: pull it up so the link's picture card shows.
        let grabber = item.nameField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3))
        grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        snap(app, language, device, "S6")
        app.terminate()

        // S4: Home search, Milk ticked in the results, the keyboard away (SM-06).
        app = launch(language)
        searchAndTick(HomeScreen(app: app).waitUntilShown(), language)
        snap(app, language, device, "S4")
        app.terminate()

        // S3: the Share composer over a product page (`-UITestsShareComposer demo`).
        app = launch(language, shareComposer: true)
        app.buttons["share.saveButton"].firstMatch.waitToAppear()
        let listPicker = app.buttons["share.listPicker"].firstMatch
        XCTAssertTrue(listPicker.label.contains(language.renovation), listPicker.label)
        app.textFields["share.priceField"].firstMatch.waitForNonEmptyValue()
        snap(app, language, device, "S3")
        app.terminate()

        // S7: the trip in euros, dark, from the top (the Tickets header first).
        app = launch(language, dark: true)
        let trip = HomeScreen(app: app).waitUntilShown().open(card: language.trip)
        trip.purchaseBar.waitToAppear()
        // Accommodation (all bought) collapsed: the Daypack row with its picture moves up out
        // from under the summary bar, which then covers only Gear's "New Item" row.
        collapse(trip, [language.accommodation])
        snap(app, language, device, "S7")
        app.terminate()
    }

    @MainActor
    private func captureIPad(_ language: Language) {
        let device = "ipad-13"
        var app = launch(language)
        let home = HomeScreen(app: app).waitUntilShown()
        let renovation = home.open(card: language.renovation)
        renovation.mustHaves.waitToAppear()
        // P1: the detail column from the top, starting at the Appliances header with all its
        // rows. Scrolling to the end (1.0) left the pinned header in place while its rows slid
        // under the nav bar: "Appliances $1,930" without rows (SM-30, not an app bug).
        collapse(renovation, [language.materials])
        snap(app, language, device, "P1")

        // P3: the item sheet over Family Gifts.
        let item = home.open(card: language.gifts).openItem(language.earbuds)
        // The form sheet ends at the top of the link card: scroll it so the "Link" section starts
        // right under the sheet's bar, with no row cut under it, and the picture shows whole.
        let sheetBar = app.buttons["itemEdit.cancelButton"].firstMatch.waitToAppear()
        scroll(item.form, until: app.descendants(matching: .any)["itemEdit.linkCard"].firstMatch,
               reachesY: sheetBar.frame.maxY + 62)
        snap(app, language, device, "P3")
        app.terminate()

        // P2: search in the sidebar, the result opens Kitchen Renovation on the highlighted row
        // (SM-09). The highlight is held (`-UITestsRowHighlightSeconds`), so the frame doesn't
        // depend on catching a 2 s window.
        app = launch(language, extra: [Launch.rowHighlightSeconds, "600"])
        let searchHome = HomeScreen(app: app).waitUntilShown().search(language.sofaQuery)
        dismissKeyboard(app, field: searchHome.searchField)
        // The one result; by name only, as "<name>, in <list>" is localized ("в списке").
        searchHome.itemResult(language.sofa).waitAndTap()
        ListDetailScreen.navigationBar(language.renovation, in: app).waitToAppear()
        let revealed = ListDetailScreen(app: app)
        revealed.itemRow(language.sofa).waitToBeHittable()
        collapse(revealed, [language.materials])
        snap(app, language, device, "P2")
        app.terminate()

        app = launch(language, dark: true)
        HomeScreen(app: app).waitUntilShown().open(card: language.trip).purchaseBar.waitToAppear()
        // P4, "wide window": the list alone. The sidebar button has no identifier, only a
        // localized label, so find it by its place: the empty-identifier button at the
        // sidebar's top right.
        let homeSettings = app.buttons["home.settingsButton"].firstMatch.waitToAppear()
        let toggle = app.buttons.matching(NSPredicate(format: "identifier == ''")).allElementsBoundByIndex
            .filter { abs($0.frame.midY - homeSettings.frame.midY) < 10 && $0.frame.minX > homeSettings.frame.maxX }
            .max { $0.frame.minX < $1.frame.minX }
        XCTAssertNotNil(toggle, "the Hide Sidebar button")
        toggle?.tap()
        homeSettings.waitToDisappear()
        snap(app, language, device, "P4")
        app.terminate()
    }

    /// S4: "milk" in Home's field, Milk (Weekly Groceries) ticked from its result, then the
    /// keyboard sent away with the query kept (spec 18 §2.4, SM-06).
    @MainActor
    private func searchAndTick(_ home: HomeScreen, _ language: Language) {
        home.search(language.milkQuery)
        home.searchItemsSection.waitToAppear()
        home.searchArchiveSection.waitToAppear()
        let checkbox = home.itemCheckboxes(language.milk).firstMatch.waitToAppear()
        checkbox.tap()
        checkbox.waitForValue(language.language == "ru" ? "Куплено" : "Bought")
        dismissKeyboard(home.app, field: home.searchField)
        XCTAssertEqual(home.searchField.value as? String, language.milkQuery, "the query stays")
    }

    /// Taps the headers of `groups` so they show only their header (name, count, total).
    @MainActor
    private func collapse(_ list: ListDetailScreen, _ groups: [String]) {
        for group in groups {
            list.groupHeader(group).waitAndTap()
            list.groupCount(group).waitToAppear()
        }
    }

    /// Scrolls `container` with slow, held drags (no momentum) until `element`'s top is at `y`
    /// (points, ±3). Measured, not a fixed distance: the scroll view keeps its touch slop, so
    /// each drag adds the slop the previous one lost.
    @MainActor
    private func scroll(_ container: XCUIElement, until element: XCUIElement, reachesY y: CGFloat) {
        var slop: CGFloat = 0
        for _ in 0..<5 {
            let before = element.waitToAppear().frame.minY
            let distance = before - y
            if abs(distance) <= 3 { return }
            let drag = distance + (distance > 0 ? slop : -slop)
            let start = container.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: distance > 0 ? 0.85 : 0.3))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -drag)),
                        withVelocity: .slow, thenHoldForDuration: 0.6)
            let moved = abs(before - element.frame.minY)
            slop = max(0, abs(drag) - moved)
        }
        XCTAssertEqual(element.frame.minY, y, accuracy: 3, "scrolled into place")
    }

    /// The keyboard's Search key: the field keeps its text, the keyboard goes away.
    @MainActor
    private func dismissKeyboard(_ app: XCUIApplication, field: XCUIElement) {
        guard app.keyboards.firstMatch.exists else { return }
        field.typeText("\n")
        app.keyboards.firstMatch.waitToDisappear()
    }

    // MARK: - Helpers

    @MainActor
    /// `dark`: the app's own Appearance setting (`@AppStorage("selectedTheme")`), set for this
    /// launch only through the arguments domain.
    private func launch(_ language: Language, shareComposer: Bool = false, dark: Bool = false,
                        extra: [String] = []) -> XCUIApplication {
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
        if UIDevice.current.userInterfaceIdiom == .pad {
            // One step larger text on the 13" iPad: the frame is shown at a fraction of its size
            // in the store, and the default size leaves the wide list sparse.
            arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        }
        arguments += extra
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// Waits for animations and pictures to settle, then keeps the screen as an attachment, and
    /// the rect around `callout`'s elements in screenshot pixels for `scripts/frame-screenshots`.
    @MainActor
    private func snap(_ app: XCUIApplication, _ language: Language, _ device: String, _ frame: String,
                      callout: [XCUIElement] = []) {
        // A screenshot, not a check: the only thing left to wait for is the end of the
        // transition and the pictures' fade-in, which no element reports.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(language.locale)_\(device)_\(frame)"
        attachment.lifetime = .keepAlways
        add(attachment)

        guard let first = callout.first else { return }
        let rect = callout.dropFirst().reduce(first.waitToAppear().frame) { $0.union($1.waitToAppear().frame) }
        let scale = screenshot.image.scale
        let pixels = ["x": rect.minX * scale, "y": rect.minY * scale, "w": rect.width * scale, "h": rect.height * scale]
            .mapValues { Int($0.rounded()) }
        guard let data = try? JSONSerialization.data(withJSONObject: pixels, options: [.sortedKeys]) else {
            return XCTFail("callout rect of \(frame)")
        }
        let rectAttachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        rectAttachment.name = "\(language.locale)_\(device)_\(frame)-callout"
        rectAttachment.lifetime = .keepAlways
        add(rectAttachment)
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
