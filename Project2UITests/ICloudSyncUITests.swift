//
//  ICloudSyncUITests.swift
//  Project2UITests
//
//  M6 without CloudKit: the account status is fixed by `-UITestsICloudStatus`,
//  the store stays in memory. Settings' iCloud row On / Off with the path in iOS Settings,
//  no button (spec 07 SC-10, BUG-41), and the empty Home on a first launch (DM-28). Every
//  status → text and "no account → no wait" are unit-tested in ICloudSyncTests (M7.6).
//  Real two-device sync (DM-26, DM-29...DM-31) is a manual test.
//  BUG-38 (spec 15): the "Keep / Delete" question when the iCloud account is gone. Which
//  launch asks, and what each answer does to the store, is unit-tested in LaunchDecisionTests;
//  the account itself is checked on a device (spec 15 §8).
//

import XCTest

final class ICloudSyncUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func settings(iCloudStatus: String?, language: String = "en", region: String = "en_US") -> SettingsScreen {
        let app = Launch.app(language: language, region: region, iCloudStatus: iCloudStatus)
        return HomeScreen(app: app).waitUntilShown().openSettings()
    }

    /// SC-10: signed in to iCloud → "On", no button.
    @MainActor
    func testAvailableAccountShowsOn() {
        let settings = settings(iCloudStatus: "available")
        settings.icloudStatus.waitForLabel(containing: "On")
        XCTAssertFalse(settings.icloudStatus.label.contains("Off"), settings.icloudStatus.label)
        settings.icloudFooter.waitForLabel(containing: "sync to your other devices")
        XCTAssertTrue(settings.icloudFooter.label.contains("To turn off sync"), "BUG-33: the path in iOS Settings")
        XCTAssertFalse(settings.icloudOpenSettings.exists, "nothing to fix while sync is on")
    }

    /// SC-10 / DM-27 / BUG-41: not signed in → "Off" and the path to turn sync on, no button
    /// (a public link opens only Sumwise's page in iOS Settings, which has no iCloud switch).
    @MainActor
    func testNoAccountShowsOffWithPathAndNoButton() {
        let settings = settings(iCloudStatus: "noAccount")
        settings.icloudStatus.waitForLabel(containing: "Off")
        settings.icloudFooter.waitForLabel(containing: "To turn on sync: Settings → [your name] → iCloud → Sumwise.")
        XCTAssertTrue(settings.icloudFooter.label.contains("Sign in to iCloud"), settings.icloudFooter.label)
        XCTAssertFalse(settings.icloudOpenSettings.exists, "BUG-41: no Open Settings button")
    }

    /// SC-10 in Russian.
    @MainActor
    func testRussianTexts() {
        let settings = settings(iCloudStatus: "noAccount", language: "ru", region: "ru_RU")
        settings.icloudStatus.waitForLabel(containing: "Выкл.")
        settings.icloudFooter.waitForLabel(containing: "Чтобы включить синхронизацию: Настройки → [ваше имя] → iCloud → Sumwise.")
        XCTAssertFalse(settings.icloudOpenSettings.exists, "BUG-41: no Open Settings button")
    }

    /// DM-28: an empty first launch with iCloud on waits for the lists instead of the onboarding.
    @MainActor
    func testEmptyFirstLaunchLooksForListsInICloud() {
        let app = Launch.app(emptyStore: true, iCloudStatus: "available", iCloudFirstImportSeconds: 60)
        let home = HomeScreen(app: app).waitUntilShown()
        home.icloudLookingState.waitToAppear()
        XCTAssertTrue(app.staticTexts["Looking for your lists in iCloud…"].exists)
        XCTAssertFalse(home.emptyState.exists, "no onboarding while iCloud may still bring lists")
        XCTAssertFalse(home.emptyStateTemplateButton.exists)
    }

    /// DM-28: the wait ends (here after 3 s, in the app after 10 s or the first import); then the onboarding.
    @MainActor
    func testLookingStateEndsWithOnboarding() {
        let app = Launch.app(emptyStore: true, iCloudStatus: "available", iCloudFirstImportSeconds: 3)
        let home = HomeScreen(app: app).waitUntilShown()
        // Whether a slow runner still sees "Looking…" is timing; the end state is not.
        home.emptyState.waitToAppear(timeout: 20)
        XCTAssertFalse(home.icloudLookingState.exists)
    }

    /// BUG-38 IO-05: iCloud is gone for a store that synced → the launch asks before Home;
    /// "Keep on This Device" opens the lists.
    @MainActor
    func testICloudOffAsksAndKeepShowsTheLists() {
        let app = Launch.app(askKeepOrDelete: true)
        app.descendants(matching: .any)["icloudOff.title"].firstMatch.waitToAppear()
        XCTAssertTrue(app.buttons["icloudOff.delete"].exists, "both answers are offered")
        XCTAssertFalse(app.buttons["home.settingsButton"].exists, "nothing opens before the answer")
        app.buttons["icloudOff.keep"].tap()
        let home = HomeScreen(app: app).waitUntilShown()
        home.card("Alex").waitToAppear()
    }
}
