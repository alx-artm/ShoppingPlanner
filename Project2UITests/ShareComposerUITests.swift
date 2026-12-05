//
//  ShareComposerUITests.swift
//  Project2UITests
//
//  Spec 06 Part B (M7, PR 1 + PR 2): the Share Extension's compose screen, shown in the app by
//  `-UITestsShareComposer <scenario>` on the seeded in-memory store (B.5). The real share
//  sheet and the extension process are checked by hand (SE-01, SE-10); this class checks
//  the screen and what Save writes. Runs on iPhone and iPad (form sheet).
//
//  Seed (`SeedData`): Alex (pinned, USD; Vacation, Birthday — Birthday has the newest item),
//  Eva (USD), Victoria (EUR). Titles come from the stub fetcher, never the network.
//

import XCTest

final class ShareComposerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: - Save

    /// SE-02 name from the app's text, SE-03/SE-04 defaults, SE-06 price, SE-08 ★, SE-09 one item.
    @MainActor
    func testSaveAddsTheItemToTheDefaultListAndGroup() {
        let app = Self.launch(scenario: "appText")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.nameField.value as? String, "KIVIK 3-seat sofa")
        XCTAssertTrue(composer.listPicker.label.contains("Alex"), composer.listPicker.label)
        XCTAssertTrue(composer.groupPicker.label.contains("Birthday"), composer.groupPicker.label)
        XCTAssertTrue(composer.priceSymbol.label.hasSuffix("$"), composer.priceSymbol.label)
        XCTAssertEqual(composer.mustHaveToggle.value as? String, "0", "★ is off by default (B6)")
        attachScreenshot(of: app, named: "composer-light")

        // Before typing: the keyboard would cover the row.
        composer.mustHaveToggle.turnOnSwitch()
        composer.priceField.tap()
        // iPad: the price is typed on the number pad popover, and the popover is closed before
        // Save, or its dismiss region eats the tap and the sheet stays (CI, PR #26).
        app.typeNumber("449", into: composer.priceField)
        app.dismissNumberPadPopover()
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let list = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        list.itemRow("KIVIK 3-seat sofa").waitToAppear()
        list.mustHaveMarker("KIVIK 3-seat sofa").waitToAppear()
        XCTAssertEqual(list.itemTotal("KIVIK 3-seat sofa").waitToAppear().label, "$449")
    }

    /// SE-04a picker: active lists, pinned first, "New List…" last; SE-04/SE-06 a new list
    /// changes the group and the currency; "New List…" (its List Info form, BUG-39) saves into a
    /// new list named "New List" when left blank (BUG-36).
    @MainActor
    func testListPickerAndNewList() {
        let app = Self.launch(scenario: "appText")
        let composer = ShareComposer(app: app).waitUntilShown()
        composer.listPicker.waitAndTap()
        let rows = ["Alex", "Eva", "Victoria"].map { app.buttons["share.listRow.\($0)"].waitToAppear() }
        let newList = app.buttons["share.newListRow"].waitToAppear()
        XCTAssertLessThan(rows[0].frame.minY, rows[1].frame.minY)
        XCTAssertLessThan(rows[1].frame.minY, rows[2].frame.minY)
        XCTAssertLessThan(rows[2].frame.minY, newList.frame.minY)

        rows[2].tap() // Victoria, EUR
        XCTAssertTrue(composer.listPicker.waitToAppear().label.contains("Victoria"))
        XCTAssertTrue(composer.priceSymbol.label.hasSuffix("€"), composer.priceSymbol.label)
        XCTAssertTrue(composer.groupPicker.label.contains("Birthday"), composer.groupPicker.label)

        composer.groupPicker.tap()
        app.buttons["share.groupRow.Vacation"].waitAndTap()
        XCTAssertTrue(composer.groupPicker.waitToAppear().label.contains("Vacation"))

        composer.listPicker.tap()
        app.buttons["share.newListRow"].waitAndTap()
        let info = ListInfoScreen(app: app).waitUntilShown()
        info.doneButton.waitAndTap()
        info.nameField.waitToDisappear()
        let newListName = composer.newListName.waitToAppear()
        XCTAssertEqual(newListName.placeholderValue, "New List", "BUG-39: no \"Wishlist\" prefill")
        XCTAssertTrue(newListName.hasEmptyText, "the name is empty: \(String(describing: newListName.value))")
        // Spec 14 SE-51: no group to pick, the row names the group Save creates.
        XCTAssertTrue(composer.groupPicker.waitToAppear().label.contains("Items (new)"), composer.groupPicker.label)
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let home = HomeScreen(app: app).waitUntilShown()
        home.open(row: "New List").itemRow("KIVIK 3-seat sofa").waitToAppear()
    }

    /// SE-05: no active list → an empty name field (placeholder "New List", BUG-39), no list picker,
    /// List Info not opened by itself; Save creates "New List" + "Items" + item.
    @MainActor
    func testEmptyStoreCreatesAList() {
        let app = Self.launch(scenario: "appText", emptyStore: true)
        let composer = ShareComposer(app: app).waitUntilShown()
        let newListName = composer.newListName.waitToAppear()
        XCTAssertEqual(newListName.placeholderValue, "New List")
        XCTAssertTrue(newListName.hasEmptyText, "the name is empty: \(String(describing: newListName.value))")
        XCTAssertFalse(ListInfoScreen(app: app).nameField.exists, "BUG-39: no List Info on launch")
        XCTAssertFalse(composer.listPicker.exists)
        XCTAssertTrue(composer.groupPicker.label.contains("Items (new)"), composer.groupPicker.label) // SE-51
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let home = HomeScreen(app: app).waitUntilShown()
        let list = home.open(row: "New List")
        list.groupHeader("Items").waitToAppear()
        list.itemRow("KIVIK 3-seat sofa").waitToAppear()
    }

    /// Spec 14 SE-50: the group picker ends with "New Group…"; the app's New Group alert (Add off
    /// while blank) names a group, the row shows "<name> (new)", Save creates it with the item.
    /// The rules (normalizing, D2 = A, reset, retry) are unit tests (`ShareComposerTests`).
    @MainActor
    func testNewGroupFromThePicker() {
        let app = Self.launch(scenario: "appText")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertTrue(composer.listPicker.label.contains("Alex"), composer.listPicker.label)
        composer.groupPicker.waitAndTap()
        let birthday = app.buttons["share.groupRow.Birthday"].waitToAppear()
        let newGroup = app.buttons["share.newGroupRow"].waitToAppear()
        XCTAssertLessThan(birthday.frame.minY, newGroup.frame.minY, "New Group… is the last row")
        newGroup.tap()

        let alert = app.alerts["New Group"].firstMatch.waitToAppear()
        let add = alert.buttons["groupName.saveButton"].firstMatch
        XCTAssertFalse(add.isEnabled, "Add is off for a blank name")
        // A system alert drops the text field's identifier (like `ListDetailScreen.typeGroupName`).
        alert.textFields.firstMatch.waitToAppear().typeText("Gifts")
        XCTAssertTrue(add.isEnabled)
        add.tap()
        alert.waitToDisappear()

        XCTAssertTrue(composer.groupPicker.waitToAppear().label.contains("Gifts (new)"), composer.groupPicker.label)
        attachScreenshot(of: app, named: "composer-new-group")
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        // The new group is last, below the seeded ones: scroll until the lazy list builds it.
        let list = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        let gifts = list.groupHeader("Gifts")
        for _ in 0..<5 where !gifts.exists {
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        }
        list.reveal(gifts)
        list.reveal(list.itemRow("KIVIK 3-seat sofa"))
    }

    /// Spec 14 SE-41, SE-43, SE-44, SE-46, BUG-39: "New List…" in the list picker opens the app's
    /// List Info form at once (create mode, no Delete); ✕ goes back to the picker with the list
    /// picked before; ✓ shows the new name, currency and budget in the composer, and the List
    /// Info row opens the same draft again; Save puts the list on Home, pinned, with its budget.
    /// The draft rules (defaults, currency → price, retry) are unit tests (`ShareComposerTests`).
    @MainActor
    func testNewListInfoSetsTheNewList() {
        let app = Self.launch(scenario: "appText")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertFalse(composer.listInfo.exists, "SE-41: no List Info row for an existing list")
        composer.listPicker.waitAndTap()
        app.buttons["share.newListRow"].waitAndTap()

        // ✕ throws the form's changes away (SE-44) and keeps the list picked before (BUG-39).
        var info = ListInfoScreen(app: app).waitUntilShown()
        XCTAssertTrue(app.navigationBars["New List"].exists)
        XCTAssertTrue(info.nameField.hasEmptyText, "BUG-39: an empty name")
        XCTAssertFalse(info.deleteButton.exists, "SE-43: no Delete")
        info.pickColor("mint")
        info.cancelButton.waitAndTap()
        info.nameField.waitToDisappear()
        app.buttons["share.listRow.Alex"].waitForSelected(true)

        app.buttons["share.newListRow"].waitAndTap()
        info = ListInfoScreen(app: app).waitUntilShown()
        info.color("blue").waitForSelected(true)
        info.typeName("Bathroom")
        info.pickColor("mint")
        info.pickSymbol("bed.double")
        // The currency before the budget: with a budget, a change asks "Prices won't be converted".
        info.openCurrencyPicker().search("EUR").pick("EUR")
        // Pin before the budget: the decimal pad would cover the switch below it.
        info.pinToggle.scrollIntoViewLazily(within: info.form, maxSwipes: 8).turnOnSwitch()
        info.typeBudget("800")
        app.dismissNumberPadPopover()
        info.doneButton.waitAndTap()
        info.nameField.waitToDisappear()

        composer.listInfo.waitForValue("Bathroom, EUR, budget €800")
        composer.newListName.waitForValue("Bathroom")
        XCTAssertTrue(composer.priceSymbol.label.hasSuffix("€"), composer.priceSymbol.label) // SE-45
        attachScreenshot(of: app, named: "composer-new-list-info")

        // The List Info row stays for later edits: the same draft.
        composer.listInfo.tap()
        info = ListInfoScreen(app: app).waitUntilShown()
        XCTAssertEqual(info.nameField.value as? String, "Bathroom", "the inline name is the form's name")
        info.cancelButton.waitAndTap()
        info.nameField.waitToDisappear()
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let home = HomeScreen(app: app).waitUntilShown()
        home.card("Bathroom").waitToAppear() // pinned
        home.open(card: "Bathroom").itemRow("KIVIK 3-seat sofa").waitToAppear()
    }

    /// Spec 14 SE-48: the draft survives picking another list and coming back; Cancel adds no list.
    @MainActor
    func testNewListDraftSurvivesListChangeAndCancel() {
        let app = Self.launch(scenario: "appText")
        let composer = ShareComposer(app: app).waitUntilShown()
        composer.listPicker.waitAndTap()
        app.buttons["share.newListRow"].waitAndTap()
        // BUG-39: the empty name opens focused; end editing so the form scrolls to Currency.
        let info = ListInfoScreen(app: app).waitUntilShown().endNameEditing()
        info.pickColor("mint")
        info.openCurrencyPicker().search("EUR").pick("EUR")
        info.doneButton.waitAndTap()
        info.nameField.waitToDisappear()
        composer.listInfo.waitForValue("New List, EUR")

        composer.listPicker.tap()
        app.buttons["share.listRow.Victoria"].waitAndTap()
        composer.listInfo.waitToDisappear()
        composer.listPicker.tap()
        app.buttons["share.newListRow"].waitAndTap()
        info.waitUntilShown().color("mint").waitForSelected(true)
        info.doneButton.waitAndTap()
        info.nameField.waitToDisappear()
        composer.listInfo.waitForValue("New List, EUR")

        composer.cancel.waitAndTap()
        composer.nameField.waitToDisappear()
        let home = HomeScreen(app: app).waitUntilShown()
        home.row("Eva").waitToAppear()
        XCTAssertFalse(home.row("New List").exists, "SE-09b: Cancel writes nothing")
        XCTAssertFalse(home.card("New List").exists)
    }

    // MARK: - Safari page (PR 2)

    /// SE-02 og:title, SE-02b picture on the card, SE-07 page price: a hint in the USD list,
    /// prefilled in the EUR list; Save stores the price and the picture (B3, SE-09).
    @MainActor
    func testSafariPagePrefillsNamePictureAndPrice() {
        let app = Self.launch(scenario: "safari")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.nameField.value as? String, "KIVIK 3-seat sofa")
        let pictured = NSPredicate(format: "value == %@", "Picture")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: pictured, object: composer.linkCard)],
                                        timeout: uiTimeout), .completed, "the og:image is on the card")
        XCTAssertTrue(composer.listPicker.label.contains("Alex"), composer.listPicker.label)
        XCTAssertEqual(composer.pagePriceHint.waitToAppear().label, "Page price: €449")
        // Empty field: XCUITest reports the placeholder as its value.
        XCTAssertTrue(["", "Price"].contains(composer.priceField.value as? String ?? ""), "USD list: the field stays empty")
        attachScreenshot(of: app, named: "composer-safari-hint")

        composer.listPicker.tap()
        app.buttons["share.listRow.Victoria"].waitAndTap()
        XCTAssertTrue(composer.listPicker.waitToAppear().label.contains("Victoria"))
        XCTAssertEqual(composer.priceField.value as? String, "449.00", "EUR list: prefilled from the page")
        XCTAssertFalse(composer.pagePriceHint.exists)
        attachScreenshot(of: app, named: "composer-safari-prefill")
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let list = HomeScreen(app: app).waitUntilShown().open(row: "Victoria")
        list.itemRow("KIVIK 3-seat sofa").waitToAppear()
        XCTAssertEqual(list.itemTotal("KIVIK 3-seat sofa").waitToAppear().label, "€449")
        let thumb = app.buttons["item.linkThumb.KIVIK 3-seat sofa"].waitToAppear()
        XCTAssertEqual(thumb.value as? String, "Picture", "the picture was saved with the item")
    }

    // MARK: - Data notes (spec 14 §4, release 1.0.1)
    // The rules (which note, when) are unit tests: ShareDataNoteTests. These two check the
    // screen: where each note shows and that it follows the field / the title lookup.

    /// SE-57: Safari sent a page without a readable price: the note under "Price" (no
    /// error), gone with a digit, back when the field is cleared; Save still works.
    @MainActor
    func testPriceNotFoundNoteFollowsThePriceField() {
        let app = Self.launch(scenario: "safariNoPrice")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.noPriceHint.waitToAppear().label, "Price not found on this page — enter it yourself.")
        XCTAssertFalse(composer.priceError.exists)
        XCTAssertFalse(composer.pagePriceHint.exists)
        attachScreenshot(of: app, named: "composer-no-price")

        composer.priceField.tap()
        app.typeNumber("9", into: composer.priceField)
        composer.noPriceHint.waitToDisappear()
        app.typeNumber(XCUIKeyboardKey.delete.rawValue, into: composer.priceField)
        composer.noPriceHint.waitToAppear()
        app.dismissNumberPadPopover()
        XCTAssertTrue(composer.save.isEnabled, "the note never blocks Save")
        composer.save.tap()
        composer.nameField.waitToDisappear()
    }

    /// SE-60 (D7 = Z-C): an app sent only the link and the title lookup answers without a
    /// title after 1 s: "open this page in Safari" under the link card; Save still works.
    /// "No note before the answer" and "no note when a title comes" are unit tests: checking
    /// an absence before a 1 s answer would race a slow runner (see `testLateTitleKeepsAnEditedName`).
    @MainActor
    func testOpenInSafariNoteWhenTheAppSentNoData() {
        let app = Self.launch(scenario: "urlOnlyNoTitle")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.nameField.value as? String, "notitle.example.com")
        let note = composer.openInSafariHint.waitToAppear()
        XCTAssertTrue(note.label.contains("open this page in Safari"), note.label)
        XCTAssertLessThanOrEqual(composer.linkCard.frame.maxY, note.frame.minY, "under the link card")
        attachScreenshot(of: app, named: "composer-open-in-safari")
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let list = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        list.itemRow("notitle.example.com").waitToAppear()
    }

    // MARK: - Name
    // Price validation (SE-06), Cancel (SE-09b) and a late title replacing an untouched name
    // (SE-02a) are rules of `ShareComposerModel`: ShareExtensionTests (M7.6).

    /// SE-02a: once the user typed, the late title only reaches the card, not the name.
    /// The test host sends the title only after the first edit (`TitleAfterEditFetcher`), so
    /// the order "typed, then title" doesn't depend on the runner's speed.
    @MainActor
    func testLateTitleKeepsAnEditedName() {
        let app = Self.launch(scenario: "urlOnlyEdit")
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.nameField.value as? String, "veryslow.example.com", "the host until the title comes")
        // At the end of the text, so the typed word is appended.
        composer.nameField.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        composer.nameField.typeText(" lamp")
        let carded = NSPredicate(format: "label CONTAINS %@", "Preview: veryslow.example.com")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: carded, object: composer.linkCard)],
                                        timeout: 15), .completed)
        XCTAssertEqual(composer.nameField.value as? String, "veryslow.example.com lamp")
    }

    // MARK: - Other screens, language, size

    /// SE-33 (spec 06 Part C): a shop app shares only a text with a link: the usual screen, the
    /// name from the text, then the page title (name untouched); Save stores the found link.
    @MainActor
    func testTextWithLinkOpensTheComposer() {
        let app = Self.launch(scenario: "textWithLink")
        let composer = ShareComposer(app: app).waitUntilShown()
        // The text name, or already the title: the stub answers after 2 s, and a slow runner
        // (iPad form sheet) can take longer to show the screen. The text name itself is a unit
        // test (SE-32, ShareExtensionTests).
        let named = composer.nameField.value as? String
        XCTAssertTrue(["Look what I found: Linen lamp", "Preview: slow.example.com"].contains(named ?? ""),
                      named ?? "nil")
        let titled = NSPredicate(format: "value == %@", "Preview: slow.example.com")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: titled, object: composer.nameField)],
                                        timeout: uiTimeout), .completed, "the stub title replaces the untouched name")
        composer.save.waitAndTap()
        composer.nameField.waitToDisappear()

        let list = HomeScreen(app: app).waitUntilShown().open(card: "Alex")
        list.itemRow("Preview: slow.example.com").waitToAppear()
    }

    /// B.2: a link that isn't a web page, a text without a link (SE-34), and a store that
    /// can't be opened.
    @MainActor
    func testUnsupportedAndUnavailableScreens() {
        let app = Self.launch(scenario: "bad")
        app.descendants(matching: .any)["share.unsupported"].firstMatch.waitToAppear()
        XCTAssertTrue(app.staticTexts["This link can't be added"].exists)
        app.buttons["share.closeButton"].waitAndTap()
        HomeScreen(app: app).waitUntilShown()

        let noLink = Self.launch(scenario: "textNoLink")
        noLink.descendants(matching: .any)["share.noLink"].firstMatch.waitToAppear()
        XCTAssertTrue(noLink.staticTexts["No link found"].exists)
        noLink.buttons["share.closeButton"].waitAndTap()
        HomeScreen(app: noLink).waitUntilShown()

        let unavailable = Self.launch(scenario: "unavailable")
        unavailable.descendants(matching: .any)["share.unavailable"].firstMatch.waitToAppear()
        unavailable.buttons["share.closeButton"].waitAndTap()
        HomeScreen(app: unavailable).waitUntilShown()
    }

    /// SE-16: Russian strings; dark mode screenshot.
    @MainActor
    func testRussianAndDark() {
        let app = Self.launch(scenario: "appText", emptyStore: true, language: "ru", region: "ru_RU", dark: true)
        let composer = ShareComposer(app: app).waitUntilShown()
        XCTAssertEqual(composer.newListName.waitToAppear().placeholderValue, "Новый список")
        XCTAssertTrue(app.navigationBars["Добавить в список"].exists)
        XCTAssertTrue(composer.priceSymbol.label.hasSuffix("₽"), composer.priceSymbol.label)
        composer.priceField.tap()
        composer.priceField.typeText("abc")
        XCTAssertEqual(composer.priceError.waitToAppear().label, "Это не цена")
        attachScreenshot(of: app, named: "composer-ru-dark")
    }

    /// SE-16: at AX5 the name wraps and Save / Cancel stay reachable.
    @MainActor
    func testAccessibilitySize() {
        let app = Self.launch(scenario: "appText", contentSize: UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue)
        let composer = ShareComposer(app: app).waitUntilShown()
        composer.save.waitToBeHittable()
        composer.cancel.waitToBeHittable()
        let window = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(composer.nameField.frame.maxX, window.maxX)
        attachScreenshot(of: app, named: "composer-ax5")
        composer.save.tap()
        composer.nameField.waitToDisappear()
    }

    // MARK: - Helpers

    @MainActor
    private static func launch(scenario: String, emptyStore: Bool = false, language: String = "en",
                               region: String = "en_US", dark: Bool = false,
                               contentSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        // Appended one by one, not one long `+` chain (type-checker time, DECISIONS Р-26).
        var arguments = [Launch.uiTests]
        if emptyStore { arguments.append(Launch.emptyStore) }
        arguments += ["-UITestsShareComposer", scenario]
        arguments += ["-UITestsLinkPreview", "stub"]
        if dark { arguments += ["-selectedTheme", "dark"] }
        if let contentSize { arguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
        arguments += Launch.locale(language: language, region: region)
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// The compose screen of the Share Extension.
@MainActor
private struct ShareComposer {
    let app: XCUIApplication

    var nameField: XCUIElement { app.textViews["share.nameField"].firstMatch.exists
        ? app.textViews["share.nameField"].firstMatch : app.textFields["share.nameField"].firstMatch }
    var listPicker: XCUIElement { app.buttons["share.listPicker"].firstMatch }
    var groupPicker: XCUIElement { app.descendants(matching: .any)["share.groupPicker"].firstMatch }
    var newListName: XCUIElement { app.textFields["share.newListName"].firstMatch }
    /// "New List" mode's List Info row (spec 14 SE-41); its value is the draft's summary.
    var listInfo: XCUIElement { app.buttons["share.newListInfo"].firstMatch }
    var priceField: XCUIElement { app.textFields["share.priceField"].firstMatch }
    var priceSymbol: XCUIElement { app.staticTexts["share.priceField.symbol"].firstMatch }
    var priceError: XCUIElement { app.staticTexts["share.priceError"].firstMatch }
    var pagePriceHint: XCUIElement { app.staticTexts["share.pagePriceHint"].firstMatch }
    var noPriceHint: XCUIElement { app.staticTexts["share.noPriceHint"].firstMatch }
    var openInSafariHint: XCUIElement { app.staticTexts["share.openInSafariHint"].firstMatch }
    var mustHaveToggle: XCUIElement { app.switches["share.mustHaveToggle"].firstMatch }
    var linkCard: XCUIElement { app.descendants(matching: .any)["share.linkCard"].firstMatch }
    var save: XCUIElement { app.buttons["share.saveButton"].firstMatch }
    var cancel: XCUIElement { app.buttons["share.cancelButton"].firstMatch }

    @discardableResult
    func waitUntilShown() -> ShareComposer {
        save.waitToAppear()
        return self
    }
}
