//
//  AppPreviewUITests.swift
//  Project2UITests
//
//  Not a test: the scripted takes of the two 1.1 App Preview videos (spec 18 §3.3, §3.4).
//  `scripts/capture-previews` records the simulator screen (`simctl io recordVideo`) around
//  each take; `scripts/frame-previews` cuts and frames the recording. The steps here are paced
//  for a viewer (fixed holds, typing at ~7 characters a second), which is why this class
//  sleeps, unlike every real UI test.
//
//  It runs only when the runner gets `PREVIEW_TAKE` (xcodebuild passes `TEST_RUNNER_PREVIEW_TAKE`
//  on to it); otherwise every method skips at once. It is in no CI list either (`NOT_IN_CI` in
//  .github/scripts/check-ui-test-lists.rb, SM-13), so neither CI nor a local ⌘U ever plays it.
//
//  Environment (set by scripts/capture-previews):
//  - PREVIEW_TAKE: `prepareA` (Safari's first-run tips, seed the on-disk store), `A`, `B`;
//  - PREVIEW_LANGUAGE: `en` or `ru`;
//  - PREVIEW_LOG: a file on the Mac; each line is a JSON event with the wall-clock time
//    (`mark`: a storyboard beat; `tap`: a touch point, 0…1 of the screen, for the hotspots;
//    `hold`: how long the still screen after it must stay in the edit; `trim`: still screens
//    in the next 3 s are cut to this length).
//
//  Video A runs real Safari on https://nordhome.shop (scripts/preview-site) and the real Share
//  Extension, on the on-disk demo store (`-UITestsDemoDataOnDisk`), so the app shows the shared
//  item afterwards. Video B runs the app on the in-memory demo store (`-UITestsDemoData`).
//

import XCTest

final class AppPreviewUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPrepareVideoA() throws {
        try requireTake("prepareA")
        let language = Language.current
        // Seed the on-disk store (and the "last used" list) once, while nothing records.
        let app = sumwiseApp(onDisk: true)
        app.launch()
        _ = HomeScreen(app: app).waitUntilShown()
        app.terminate()

        // Safari's first-run tips ("View Bookmarks, Share Menu…") and the page cache.
        let safari = XCUIApplication(bundleIdentifier: Self.safariID)
        safari.open(language.pageURL)
        _ = safari.wait(for: .runningForeground, timeout: 20)
        pause(4)
        dismissSafariTips(safari)
        // Open the share sheet once, so the next one comes up without a first-time delay.
        openShareSheet(in: safari, logging: false)
        let sumwise = shareSheetSumwise(in: safari)
        XCTAssertTrue(sumwise.waitForExistence(timeout: 10), "Sumwise in the share sheet\n\(safari.debugDescription)")
        closeShareSheet(in: safari)
        safari.terminate()
    }

    /// Video A, "Share from Safari" (§3.3).
    @MainActor
    func testVideoA() throws {
        try requireTake("A")
        let language = Language.current
        let safari = XCUIApplication(bundleIdentifier: Self.safariID)
        safari.open(language.pageURL)
        _ = safari.wait(for: .runningForeground, timeout: 20)
        dismissSafariTips(safari)
        // Wait for the page (its title), then let the picture settle.
        let heading = safari.webViews.staticTexts[language.product].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 20), "the product page")
        pause(1.5)

        mark("safari")
        // The product, its picture and price are all in view: no scroll. Scrolling would
        // minimise Safari's bottom bar and hide ⋯ (spec 18 §3.3 asked for a short scroll).
        // Safari and the share sheet stay under 6 s in all (SM-21).
        hold(1.4)

        mark("share")
        openShareSheet(in: safari, logging: true)
        let sumwise = shareSheetSumwise(in: safari)
        XCTAssertTrue(sumwise.waitForExistence(timeout: 10), "Sumwise in the share sheet")
        hold(0.8)
        tap(sumwise, in: safari)
        // The extension's sheet is blank for a moment while it loads: keep only a glimpse of it.
        log(["trim": 0.15])

        // The composer, filled in from the page: picture, name, list, price.
        let save = safari.buttons["share.saveButton"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15), "the composer\n\(safari.debugDescription)")
        mark("composer")
        let price = safari.textFields["share.priceField"].firstMatch
        waitForNonEmpty(price)
        hold(3.6)
        let mustHave = safari.switches["share.mustHaveToggle"].firstMatch
        tap(mustHave, in: safari, at: CGVector(dx: 0.92, dy: 0.5))
        hold(2.0)
        mark("save")
        tap(save, in: safari)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "the composer closes")
        // The edit leaves Safari here, with a dissolve into the app.
        mark("savedSafari")
        pause(1.0)

        // Sumwise: Kitchen Renovation with the new ★ row in Furniture. Via the Home Screen, so
        // the status bar has no "◀ Safari" back link (the app isn't opened from Safari).
        XCUIDevice.shared.press(.home)
        pause(1.0)
        let app = sumwiseApp(onDisk: true)
        app.launch()
        let home = HomeScreen(app: app).waitUntilShown()
        home.card(language.renovation).waitToAppear()
        pause(0.5)
        mark("app")
        hold(2.0)
        tap(home.card(language.renovation), in: app)
        let list = ListDetailScreen(app: app)
        let row = list.itemRow(language.product).waitToAppear()
        hold(2.2)
        // Bring the new row up, so it and the summary bar are both in view.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -170)),
                    withVelocity: 150, thenHoldForDuration: 0.3)
        XCTAssertTrue(row.exists, "the shared row")
        hold(5.0)
        mark("end")
        pause(0.5)
        app.terminate()
    }

    /// Video B, "Search and tick off" (§3.4).
    @MainActor
    func testVideoB() throws {
        try requireTake("B")
        let language = Language.current
        let app = sumwiseApp(onDisk: false)
        app.launch()
        let home = HomeScreen(app: app).waitUntilShown()
        home.card(language.renovation).waitToAppear()
        pause(1.5)

        mark("home")
        hold(1.5)
        let field = home.searchField.waitToAppear()
        tap(field, in: app)
        pause(0.6)
        type(language.milkQuery, into: field)
        let milk = checkbox(language.milk, in: app)
        XCTAssertTrue(milk.waitForExistence(timeout: 5), "Milk in the results")
        hold(1.6)
        mark("tick")
        tap(milk, in: app)
        milk.waitForValue(language.bought)
        hold(2.0)

        clear(field, in: app)
        type(language.eggsQuery, into: field)
        let eggs = checkbox(language.eggs, in: app)
        XCTAssertTrue(eggs.waitForExistence(timeout: 5), "Eggs in the results")
        hold(0.8)
        tap(eggs, in: app)
        eggs.waitForValue(language.bought)
        hold(1.3)

        clear(field, in: app)
        type(language.sofaQuery, into: field)
        let sofa = home.itemResult(language.sofa).waitToAppear()
        hold(1.6)
        mark("jump")
        tap(sofa, in: app, at: CGVector(dx: 0.6, dy: 0.5))
        let list = ListDetailScreen(app: app)
        list.itemRow(language.sofa).waitToAppear()
        // The push, the scroll and the 2 s highlight (SR-23).
        hold(1.2)

        mark("filter")
        tap(list.searchButton.waitToAppear(), in: app)
        let listField = app.searchFields.firstMatch.waitToAppear()
        pause(0.5)
        type(language.lightQuery, into: listField)
        list.itemRow(language.pendant).waitToAppear()
        hold(2.0)
        tap(searchCloseButton(in: app), in: app)
        list.summary.waitToAppear()
        hold(1.5)

        mark("back")
        tap(list.backButton.waitToAppear(), in: app)
        // Home still shows the last query: close the search, back to the opening screen.
        let close = app.buttons.matching(Self.closeLabels).firstMatch
        if close.waitForExistence(timeout: 3) {
            pause(0.4)
            tap(close, in: app)
        }
        home.card(language.renovation).waitToAppear()
        hold(1.8)
        mark("end")
        pause(0.5)
    }

    // MARK: - Language

    /// The demo data and the shop page in one language (`DemoData`, `DemoProduct`).
    struct Language {
        let code: String
        let region: String
        let pageURL: URL
        let product: String
        let renovation: String
        let milk: String
        let eggs: String
        let sofa: String
        let pendant: String
        let milkQuery: String
        let eggsQuery: String
        let sofaQuery: String
        let lightQuery: String
        /// The checkbox's accessibility value when ticked.
        let bought: String

        static let english = Language(
            code: "en", region: "en_US", pageURL: URL(string: "https://nordhome.shop/p/oak-side-table/")!,
            product: "Oak side table", renovation: "Kitchen Renovation", milk: "Milk", eggs: "Eggs",
            sofa: "Velvet sofa", pendant: "Pendant lights", milkQuery: "milk", eggsQuery: "eggs",
            sofaQuery: "sofa", lightQuery: "light", bought: "Bought")
        static let russian = Language(
            code: "ru", region: "ru_RU", pageURL: URL(string: "https://nordhome.shop/ru/p/oak-side-table/")!,
            product: "Приставной столик из дуба", renovation: "Ремонт кухни", milk: "Молоко", eggs: "Яйца",
            sofa: "Бархатный диван", pendant: "Подвесные светильники", milkQuery: "молок", eggsQuery: "яйц",
            sofaQuery: "диван", lightQuery: "свет", bought: "Куплено")

        static var current: Language {
            ProcessInfo.processInfo.environment["PREVIEW_LANGUAGE"] == "ru" ? .russian : .english
        }
    }

    // MARK: - Launch

    static let safariID = "com.apple.mobilesafari"

    /// `onDisk`: video A's on-disk demo store, which the Share Extension writes to. Otherwise
    /// video B's in-memory one.
    @MainActor
    private func sumwiseApp(onDisk: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        let language = Language.current
        var arguments = onDisk ? ["-UITestsDemoDataOnDisk"] : [Launch.uiTests, "-UITestsDemoData"]
        arguments += ["-UITestsLinkPreview", "stub"]
        if let picture = Bundle(for: Self.self).url(forResource: "side-table", withExtension: "png") {
            arguments += ["-UITestsDemoPictures", picture.deletingLastPathComponent().path]
        }
        arguments += ["-selectedTheme", "light"]
        arguments += Launch.locale(language: language.code, region: language.region)
        app.launchArguments = arguments
        return app
    }

    private func requireTake(_ take: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PREVIEW_TAKE"] == take,
                          "An App Preview take, run by scripts/capture-previews (PREVIEW_TAKE=\(take))")
    }

    // MARK: - Safari and the share sheet

    /// Closes Safari's tip bubbles, if any.
    @MainActor
    private func dismissSafariTips(_ safari: XCUIApplication) {
        for _ in 0..<3 {
            let close = safari.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Закрыть"]))
                .allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > safari.frame.height * 0.4 }
            guard let close else { return }
            close.tap()
            pause(0.8)
        }
    }

    /// Safari on iOS 26: ⋯ in the bottom bar, then Share.
    @MainActor
    private func openShareSheet(in safari: XCUIApplication, logging: Bool) {
        let more = safari.buttons.matching(NSPredicate(format: "identifier == %@ OR label IN %@", "MoreMenuButton",
                                                       ["More", "Ещё", "Еще", "Другие действия"])).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "Safari's ⋯ button\n\(safari.debugDescription)")
        logging ? tap(more, in: safari) : more.tap()
        pause(logging ? 0.9 : 1)
        let share = safari.buttons.matching(NSPredicate(format: "label IN %@", ["Share", "Поделиться"])).firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "Share in Safari's menu\n\(safari.debugDescription)")
        logging ? tap(share, in: safari) : share.tap()
    }

    /// Our extension in the share sheet's app row ("Sumwise").
    @MainActor
    private func shareSheetSumwise(in safari: XCUIApplication) -> XCUIElement {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let inSafari = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'Sumwise'"))
            .matching(.cell, identifier: nil).firstMatch
        if inSafari.waitForExistence(timeout: 5) { return inSafari }
        let any = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'Sumwise'")).firstMatch
        if any.exists { return any }
        return springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'Sumwise'")).firstMatch
    }

    @MainActor
    private func closeShareSheet(in safari: XCUIApplication) {
        let close = safari.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Закрыть"])).firstMatch
        if close.exists { close.tap() } else { safari.swipeDown(velocity: .fast) }
        pause(1)
    }

    // MARK: - Paced input

    /// Types the query; XCUITest presses the keys one by one at about a person's speed. One
    /// `typeText` per character would cost ~1 s each (it waits for the app to settle).
    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        field.typeText(text)
    }

    /// The field's ⓧ, so the next query starts from empty.
    @MainActor
    private func clear(_ field: XCUIElement, in app: XCUIApplication) {
        pause(0.3)
        let clear = field.buttons.firstMatch
        if clear.exists {
            tap(clear, in: app)
        } else {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        }
        pause(0.5)
    }

    /// The system button that closes a search field, in both languages.
    static var closeLabels: NSPredicate { NSPredicate(format: "label IN %@",
                                         ["close", "Close", "Cancel", "закрыть", "Закрыть", "Отменить", "Отмена"]) }

    @MainActor
    private func searchCloseButton(in app: XCUIApplication) -> XCUIElement {
        let close = app.buttons.matching(Self.closeLabels).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the search field's close button\n\(app.debugDescription)")
        return close
    }

    /// The search result's checkbox of `item` (its label is the item name, SR-70).
    @MainActor
    private func checkbox(_ item: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
                                         "search.item.checkbox.", item)).firstMatch
    }

    @MainActor
    private func waitForNonEmpty(_ field: XCUIElement) {
        let filled = NSPredicate { element, _ in
            guard let value = (element as? XCUIElement)?.value as? String else { return false }
            return !value.isEmpty && value != (element as? XCUIElement)?.placeholderValue
        }
        let expectation = XCTNSPredicateExpectation(predicate: filled, object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, "the price is prefilled")
    }

    // MARK: - Log

    /// Taps `element` and logs the point for the touch hotspot.
    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication, at offset: CGVector = CGVector(dx: 0.5, dy: 0.5)) {
        let frame = element.frame
        let screen = app.frame
        let point = CGPoint(x: frame.minX + frame.width * offset.dx, y: frame.minY + frame.height * offset.dy)
        log(["tap": [Double(point.x / screen.width), Double(point.y / screen.height)]])
        element.coordinate(withNormalizedOffset: offset).tap()
    }

    private func mark(_ name: String) {
        log(["mark": name])
    }

    private func log(_ fields: [String: Any]) {
        guard let path = ProcessInfo.processInfo.environment["PREVIEW_LOG"] else { return }
        var event = fields
        event["t"] = Date().timeIntervalSince1970
        guard let data = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys]) else { return }
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        handle.write(data + Data("\n".utf8))
        try? handle.close()
    }

    /// A viewer's pause: the take is watched, not checked.
    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// A pause the edit must keep: scripts/frame-previews shortens every still stretch of the
    /// recording (XCUITest's own waits between steps) but keeps `seconds` of the one that
    /// follows this event. The extra half second is material for the cut.
    private func hold(_ seconds: TimeInterval) {
        log(["hold": seconds])
        pause(seconds + 0.5)
    }
}
