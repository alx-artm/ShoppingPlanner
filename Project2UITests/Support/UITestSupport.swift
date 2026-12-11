//
//  UITestSupport.swift
//  Project2UITests
//
//  Launching the app in test mode and small XCUIElement helpers.
//  Rule: never sleep. Every step waits for the element it needs.
//

import UIKit
import XCTest

enum Launch {
    /// Launch arguments understood by `LaunchConfiguration` in the app.
    static let uiTests = "-UITests"
    static let emptyStore = "-UITestsEmptyStore"

    /// Fixed language and region, so number formatting ("1,234.5") is the same on every machine.
    static func locale(language: String = "en", region: String = "en_US") -> [String] {
        ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
    }

    /// Keeps the "Undo" toast for this many seconds instead of 4.
    static let undoToastSeconds = "-UITestsUndoToastSeconds"
    /// Keeps the row highlight after a purchase bar tap for this many seconds instead of ~1.
    static let rowHighlightSeconds = "-UITestsRowHighlightSeconds"
    /// Inserts the inline price / link field this many seconds after [Price] / [Link].
    static let inlineFieldDelaySeconds = "-UITestsInlineFieldDelaySeconds"
    /// The delay `app(slowInlineFields: true)` asks for.
    static let slowInlineFieldSeconds = 3
    /// The inline name field loses the keyboard once, inside a view update, at the first character.
    static let dropInlineNameFocus = "-UITestsDropInlineNameFocus"
    /// Turns the hidden Tip Jar on (spec 12, TJ-03).
    static let tipJar = "-UITestsTipJar"
    /// With `tipJar`: a scripted store instead of StoreKit (`ScriptedTipJarStore.Scenario`).
    static let tipJarScenario = "-UITestsTipJarScenario"
    /// A fixed iCloud account status (`CKAccountStatus` case name), no CloudKit (SC-10).
    static let iCloudStatus = "-UITestsICloudStatus"
    /// With `iCloudStatus`: an empty Home waits this many seconds for the first iCloud import (DM-28).
    static let iCloudFirstImportSeconds = "-UITestsICloudFirstImportSeconds"
    /// Empty groups seeded after Alex's own, comma-separated (`SeedData.appendGroups`, M7.6).
    static let alexExtraGroups = "-UITestsAlexExtraGroups"
    /// Shows the "touch and hold a tile" tip; every other launch hides all tips (BUG-35).
    static let showUnpinTip = "-UITestsShowUnpinTip"
    /// BUG-38: the launch starts with "Keep on this device / Delete from this device" (spec 15 IO-05).
    static let askKeepOrDelete = "-UITestsAskKeepOrDelete"
    /// Seed lists moved to the Archive, comma-separated (`SeedData.archive`, M7.6).
    static let archivedLists = "-UITestsArchivedLists"

    /// In-memory store with `SeedData` (or empty with `emptyStore: true`), in English / en_US
    /// unless another language and region are given.
    ///
    /// `longUndoToast`: the toast stays a minute. For tests that act while it is on screen:
    /// its 4-second timer is wall-clock time, and on a slow CI runner the steps between the
    /// deletion and the tap can take longer. When the toast leaves, the bottom inset shrinks
    /// and the rows move down ~50 pt, so a tap aimed a moment before lands on the row above.
    ///
    /// `toastSeconds`: a toast that stays this long, for a test that must see it appear AND go.
    /// The 4-second toast can come and go before a slow CI runner first looks for it
    /// (CI run 44711126998: shown for 4.5 s on video, first query a moment after it left).
    ///
    /// `longRowHighlight`: the row picked in the purchase bar stays highlighted a minute
    /// instead of ~1 s, so the test checks it without racing that timer.
    ///
    /// `slowInlineFields`: the inline price / link field appears `slowInlineFieldSeconds` after
    /// its accessory button, as on a slow device, to prove the keyboard still moves to it.
    /// 3 s, not 1: on a slow CI runner XCUITest's tap plus its wait for idle took more than
    /// a second (CI run 44544413753, iPad), so the field was already there when checked.
    ///
    /// `dropInlineNameFocus`: the inline name field loses the keyboard once, inside a view update,
    /// at the first typed character, to prove it takes the keyboard back.
    ///
    /// `contentSize`: a Dynamic Type size for this launch only (`UIContentSizeCategory` raw
    /// value, e.g. `UIContentSizeCategory.accessibilityLarge.rawValue`), the simulator's
    /// setting is left alone.
    ///
    /// `tipJar`: the hidden Tip Jar is on. `tipJarScenario` (e.g. "success", "cancel") swaps
    /// StoreKit for a scripted store; without it the app uses StoreKit and `TipJar.storekit`.
    ///
    /// `iCloudStatus`: the iCloud account status Settings shows ("available", "noAccount",
    /// "restricted", ...). Without it the app behaves as a build without iCloud ("Off").
    /// `iCloudFirstImportSeconds`: with it, an empty Home shows "Looking for your lists in
    /// iCloud…" that long, as if the first import hadn't arrived yet.
    ///
    /// `alexExtraGroups`: empty groups seeded after Alex's Vacation and Birthday, for a test
    /// that needs more groups. Much faster than ⋯ → Add Group in the test (M7.6).
    ///
    /// `showUnpinTip`: the one-time "touch and hold a tile" tip is shown (BUG-35).
    ///
    /// `askKeepOrDelete`: the launch asks "Keep / Delete" before Home (BUG-38, spec 15 IO-05).
    ///
    /// `archivedLists`: these seed lists start in the Archive, instead of a swipe per list.
    @MainActor
    static func app(emptyStore: Bool = false, language: String = "en", region: String = "en_US",
                    longUndoToast: Bool = false, toastSeconds: Int? = nil,
                    longRowHighlight: Bool = false,
                    slowInlineFields: Bool = false,
                    dropInlineNameFocus: Bool = false,
                    contentSize: String? = nil,
                    tipJar: Bool = false, tipJarScenario: String? = nil,
                    iCloudStatus: String? = nil, iCloudFirstImportSeconds: Int? = nil,
                    alexExtraGroups: [String] = [], showUnpinTip: Bool = false,
                    askKeepOrDelete: Bool = false, archivedLists: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Appended one by one: one long `+` chain of optional arrays takes the
        // type checker too long on newer Xcode (CI failed with "unable to type-check").
        var arguments: [String] = [uiTests]
        if emptyStore { arguments.append(Launch.emptyStore) }
        if longUndoToast { arguments += [undoToastSeconds, "60"] }
        if let toastSeconds { arguments += [undoToastSeconds, String(toastSeconds)] }
        if longRowHighlight { arguments += [rowHighlightSeconds, "60"] }
        if slowInlineFields { arguments += [inlineFieldDelaySeconds, String(slowInlineFieldSeconds)] }
        if dropInlineNameFocus { arguments.append(Launch.dropInlineNameFocus) }
        if let contentSize { arguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
        if tipJar { arguments.append(Launch.tipJar) }
        if let tipJarScenario { arguments += [Launch.tipJarScenario, tipJarScenario] }
        if let iCloudStatus { arguments += [Launch.iCloudStatus, iCloudStatus] }
        if let iCloudFirstImportSeconds { arguments += [Launch.iCloudFirstImportSeconds, String(iCloudFirstImportSeconds)] }
        if showUnpinTip { arguments.append(Launch.showUnpinTip) }
        if askKeepOrDelete { arguments.append(Launch.askKeepOrDelete) }
        if !alexExtraGroups.isEmpty { arguments += [Launch.alexExtraGroups, alexExtraGroups.joined(separator: ",")] }
        if !archivedLists.isEmpty { arguments += [Launch.archivedLists, archivedLists.joined(separator: ",")] }
        arguments += locale(language: language, region: region)
        app.launchArguments = arguments
        app.launch()
        return app
    }
}

/// Default timeout for UI to appear. Generous for slow CI, but the wait ends
/// as soon as the element shows up, so passing tests stay fast.
let uiTimeout: TimeInterval = 10

extension XCUIElement {
    /// Waits until the element exists, fails the test (at the caller's line) otherwise.
    @MainActor
    @discardableResult
    func waitToAppear(timeout: TimeInterval = uiTimeout,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(waitForExistence(timeout: timeout),
                      "\(self) did not appear in \(timeout)s", file: file, line: line)
        return self
    }

    /// Waits until the element is gone.
    @MainActor
    func waitToDisappear(timeout: TimeInterval = uiTimeout,
                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForNonExistence(timeout: timeout),
                      "\(self) is still on screen after \(timeout)s", file: file, line: line)
    }

    /// Waits for the element and taps it.
    @MainActor
    func waitAndTap(timeout: TimeInterval = uiTimeout,
                    file: StaticString = #filePath, line: UInt = #line) {
        waitToAppear(timeout: timeout, file: file, line: line).tap()
    }

    /// `isHittable` that answers `false`, instead of failing the test, while the element exists
    /// but has no measurable frame.
    ///
    /// XCTest doesn't answer `isHittable` for such an element: it fails the test on the spot
    /// ("Failed to determine hittability … Activation point invalid and no suggested hit points
    /// based on element frame"), and a wait never gets to ask again. On a slow runner the
    /// accessibility snapshot can come back like that for a moment: CI run 45367661367 (iPad,
    /// AX-L), right after Add Group, `group.header.Groceries` and every ancestor up to the window
    /// had the frame {{inf, inf}, {0, 0}}, while the screen recording shows the header settled
    /// on screen. Asking for the frame first turns that moment into "not yet".
    @MainActor
    var isOnScreenAndHittable: Bool {
        guard exists else { return false }
        let frame = frame
        guard frame.minX.isFinite, frame.minY.isFinite, frame.width > 0, frame.height > 0 else {
            return false
        }
        return isHittable
    }

    /// Waits until the element exists *and* is hittable (on screen, not covered,
    /// not mid-animation). Gestures sent before that can be silently lost.
    /// Not the `"exists == true AND hittable == true"` predicate: see `isOnScreenAndHittable`.
    ///
    /// When the wait times out, the element gets one last look before the test fails. One check
    /// is three accessibility queries (exists, frame, isHittable). On a slow runner each query can
    /// take 3–4 s, so a single check outlasts the whole timeout and the waiter gives up while
    /// the check is still running, whatever it would answer. CI run 48741475767 (iPhone 17 Pro,
    /// iOS 26.5): the item details Must-Have switch, settled on screen in the recording, failed
    /// "not hittable after 10.0s" after one ~9 s check, at a different step on the try and on
    /// the retry. The last look costs nothing when the element is hittable in time.
    @MainActor
    @discardableResult
    func waitToBeHittable(timeout: TimeInterval = uiTimeout,
                          file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = self
        let predicate = NSPredicate { _, _ in
            MainActor.assumeIsolated { element.isOnScreenAndHittable }
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        if result != .completed && !isOnScreenAndHittable {
            XCTFail("\(self) is not hittable after \(timeout)s (waiter: \(result.rawValue))",
                    file: file, line: line)
        }
        return self
    }

    /// Waits until this element is hittable or `other` exists, whichever comes first.
    /// Returns `true` if `other` showed up; fails the test if neither happens in time.
    @MainActor
    @discardableResult
    func waitToBeHittable(orUntil other: XCUIElement, timeout: TimeInterval = uiTimeout,
                          file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if other.exists { return true }
            if isOnScreenAndHittable { return false }
            // The wait for `other` paces the loop (no sleep) and ends early if it appears.
        } while !other.waitForExistence(timeout: 0.5) && Date() < deadline
        if other.exists { return true }
        // A last look, as in `waitToBeHittable(timeout:)`: the last check can outlast the deadline.
        if isOnScreenAndHittable { return false }
        XCTFail("\(self) is not hittable (and \(other) did not appear) after \(timeout)s",
                file: file, line: line)
        return false
    }

    /// Scrolls `container` until this element is hittable, at most `maxSwipes` times.
    ///
    /// An element can exist but sit under the floating tab bar or below the fold
    /// (smaller screens, CI simulators); gestures on it would hit something else.
    /// Each swipe is a deliberate scroll, so it stops as soon as the element is reachable.
    @MainActor
    @discardableResult
    func scrollIntoView(within container: XCUIElement, maxSwipes: Int = 4,
                        file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        waitToAppear(file: file, line: line)
        var swipes = 0
        while !isOnScreenAndHittable && swipes < maxSwipes {
            container.swipeUp(velocity: .slow)
            swipes += 1
        }
        return self
    }

    /// Like `scrollIntoView`, for lazy containers (Form, LazyVGrid) where the element
    /// is not even in the hierarchy until it is scrolled near the screen.
    @MainActor
    @discardableResult
    func scrollIntoViewLazily(within container: XCUIElement, maxSwipes: Int = 6,
                              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        var swipes = 0
        while !isOnScreenAndHittable && swipes < maxSwipes {
            container.swipeUp(velocity: .slow)
            swipes += 1
        }
        return waitToBeHittable(file: file, line: line)
    }

    /// Performs a gesture on this element until `result` appears, at most `attempts` times.
    ///
    /// Gestures (long press, swipe) are timing-sensitive: on a slow machine (CI) the
    /// system can drop one that lands while the view is still settling. A tap is
    /// re-sent automatically by XCTest, a gesture is not, so we retry it ourselves.
    /// Each attempt waits for the element to be hittable first; no sleeps.
    ///
    /// A missed gesture can also do something else: when the app is too busy to see the
    /// touch go down and up in time, a long press arrives as a tap (on a Home tile that runs
    /// the Menu's primary action and opens the list). `recover` runs before each retry and
    /// brings the screen back (e.g. goes back to Home) so the element can be pressed again.
    @MainActor
    @discardableResult
    func perform(_ gestureName: String,
                 until result: XCUIElement,
                 attempts: Int = 3,
                 resultTimeout: TimeInterval = 5,
                 file: StaticString = #filePath, line: UInt = #line,
                 recover: () -> Void = {},
                 _ gesture: (XCUIElement) -> Void) -> XCUIElement {
        for attempt in 1...max(attempts, 1) {
            // A late result from the previous attempt counts, and pressing again
            // on top of an open menu would dismiss it.
            if result.exists { return result }
            if attempt > 1 { recover() }
            // A menu that opens late covers this element (not hittable): wait for either.
            if waitToBeHittable(orUntil: result, file: file, line: line) { return result }
            gesture(self)
            if result.waitForExistence(timeout: resultTimeout) { return result }
        }
        XCTFail("\(gestureName) on \(self) did not reveal \(result) after \(attempts) attempts "
                + "(\(resultTimeout)s each)", file: file, line: line)
        return result
    }

    /// Taps this element until `outcome` is met, at most `attempts` taps.
    ///
    /// For taps that navigate or run a swipe action. On a slow machine (CI) a tap can be
    /// synthesized and still never reach the control: the app is responsive, nothing happens
    /// (CI run 44785776879: a Home row and the swipe "Archive" button). XCTest does not resend
    /// it, so we do.
    ///
    /// A second tap is sent only when BOTH hold after `resultTimeout`:
    /// - the outcome is not met (checked first, so a tap that worked is never repeated), and
    /// - this element is still on screen and hittable. A tap that worked but is slow moves the
    ///   screen (push, sheet, row removed) and the element leaves or gets covered: then we only
    ///   wait longer for the outcome. On iPad a list row stays hittable beside the opened list;
    ///   tapping it again just selects the same list.
    @MainActor
    @discardableResult
    func tap(until outcome: TapOutcome,
             attempts: Int = 3,
             resultTimeout: TimeInterval = 5,
             file: StaticString = #filePath, line: UInt = #line) -> Bool {
        // The first tap needs only existence, as `waitAndTap` did: some controls (rows under
        // a toolbar, swipe buttons mid-animation) report not hittable yet take the tap.
        waitToAppear(file: file, line: line)
        for attempt in 1...max(attempts, 1) {
            if attempt > 1 {
                if outcome.isMet { return true }
                guard isOnScreenAndHittable else { break }
            }
            tap()
            if outcome.wait(timeout: resultTimeout) { return true }
        }
        if outcome.wait(timeout: uiTimeout) { return true }
        XCTFail("Tap on \(self) did not lead to \(outcome.summary) (up to \(attempts) taps, "
                + "\(resultTimeout)s each, then \(uiTimeout)s)", file: file, line: line)
        return false
    }

    /// Turns a `Toggle` row on (see `setSwitch`).
    @MainActor
    func turnOnSwitch(file: StaticString = #filePath, line: UInt = #line) {
        setSwitch(isOn: true, file: file, line: line)
    }

    /// Sets a `Toggle` row in a Form to on or off by tapping the switch itself, until the row's
    /// `value` says so, at most `attempts` taps.
    ///
    /// The row is a Switch the width of the cell (identifier, label, value); the control that
    /// takes the tap is a Switch inside it (iPhone 17 Pro: row 370 pt wide, inner switch 63 pt at
    /// its trailing edge). Tapping the middle of the row hits the label and does nothing, and the
    /// old tap at 95 % of the row width landed 4.5 pt from the switch's edge, sent at once, with
    /// no hittability wait and no retry. CI run 46628059787 (PR #33, iPhone 17 Pro, iOS 26.5):
    /// the Share composer's Must-Have switch stayed off on the try and on the retry.
    ///
    /// Here each tap goes to the centre of the inner switch once it is hittable. The value is
    /// read before each tap and a tap goes out only while the switch still shows the old value,
    /// so a retry never undoes a tap that arrived late (as `press(_:untilValueOf:)` does for ⇧⌘M).
    /// Each tap is a named step in the test report, so a run that needed a retry shows it.
    @MainActor
    func setSwitch(isOn: Bool, attempts: Int = 3, resultTimeout: TimeInterval = 5,
                   file: StaticString = #filePath, line: UInt = #line) {
        let expected = isOn ? "1" : "0"
        waitToAppear(file: file, line: line)
        let isExpected = NSPredicate(format: "value == %@", expected)
        for attempt in 1...max(attempts, 1) {
            if value as? String == expected { return }
            // Looked up per attempt: the row can be re-created between taps.
            let knob = switches.firstMatch
            XCTContext.runActivity(named: "Tap \(identifier) switch → \(expected) (attempt \(attempt))") { _ in
                if knob.exists {
                    knob.waitToBeHittable(file: file, line: line).tap()
                } else {
                    // No inner switch reported: the switch sits at the row's trailing edge.
                    waitToBeHittable(file: file, line: line)
                    coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
                }
            }
            let changed = XCTNSPredicateExpectation(predicate: isExpected, object: self)
            if XCTWaiter().wait(for: [changed], timeout: resultTimeout) == .completed { return }
        }
        XCTFail("\(self) value is '\(value as? String ?? "nil")', expected '\(expected)' after "
                + "\(attempts) taps (\(resultTimeout)s each)", file: file, line: line)
    }

    /// Waits until `label` equals `expected` (labels update asynchronously after a tap).
    @MainActor
    func waitForLabel(_ expected: String, timeout: TimeInterval = uiTimeout,
                      file: StaticString = #filePath, line: UInt = #line) {
        waitToAppear(timeout: timeout, file: file, line: line)
        let predicate = NSPredicate(format: "label == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed,
                       "label is '\(label)', expected '\(expected)'", file: file, line: line)
    }

    /// Waits until the text in `value` equals `expected`. Typing (`app.typeText`) returns
    /// before the app has handled the last keys, so reading `value` right after it can see
    /// only part of the text (CI run 44339039959: "kites.example" for "kites.example.com").
    @MainActor
    func waitForValue(_ expected: String, timeout: TimeInterval = uiTimeout,
                      file: StaticString = #filePath, line: UInt = #line) {
        waitToAppear(timeout: timeout, file: file, line: line)
        let predicate = NSPredicate(format: "value == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed,
                       "value is '\(value as? String ?? "nil")', expected '\(expected)'",
                       file: file, line: line)
    }

    /// Waits until `label` contains `fragment`.
    @MainActor
    func waitForLabel(containing fragment: String, timeout: TimeInterval = uiTimeout,
                      file: StaticString = #filePath, line: UInt = #line) {
        waitToAppear(timeout: timeout, file: file, line: line)
        let predicate = NSPredicate(format: "label CONTAINS %@", fragment)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed,
                       "label is '\(label)', expected it to contain '\(fragment)'", file: file, line: line)
    }

    /// An empty text field. A bare `TextField` reports its placeholder as the value when empty,
    /// one inside `LabeledContent` reports "" (iOS 26.5, BUG-39 composer name): accept both.
    @MainActor
    var hasEmptyText: Bool {
        let text = value as? String ?? ""
        return text.isEmpty || text == placeholderValue
    }

    /// Waits until the element has the keyboard focus; `false` after the timeout.
    @MainActor
    func waitForKeyboardFocus(timeout: TimeInterval = uiTimeout) -> Bool {
        let predicate = NSPredicate(format: "hasKeyboardFocus == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Waits until the element is (not) enabled, e.g. ✓ after a change.
    @MainActor
    func waitForEnabled(_ enabled: Bool, timeout: TimeInterval = uiTimeout,
                        file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "enabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "\(self) enabled != \(enabled)", file: file, line: line)
    }

    /// Waits until the element is (not) selected, e.g. a checkbox.
    @MainActor
    func waitForSelected(_ selected: Bool, timeout: TimeInterval = uiTimeout,
                         file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "selected == %@", NSNumber(value: selected))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "\(self) selected != \(selected)", file: file, line: line)
    }
}

// MARK: - Number pad on iPad

/// On iPad (iPadOS 26+) a `.decimalPad` / `.numberPad` field doesn't get the docked keyboard:
/// its keys open in a small popover next to the field, and the system puts a full-window
/// "dismiss popup" region behind it. The first tap outside the popover only closes it; it
/// never reaches the button under the finger (a real user taps twice too). So after a price,
/// quantity or budget, a tap on ✓, Cancel or an accessory button was silently lost.
///
/// `typeText` makes it worse: XCTest sends hardware key events, iPad switches to its
/// hardware-keyboard mode (the popover goes, a 64 pt bar stays), and the next touch is spent
/// switching back to the on-screen keyboard. So on iPad numbers are typed on the popover's
/// own keys, and the popover is closed on purpose before the next tap.
/// On iPhone the number pad is docked: both helpers fall back to plain typing / do nothing.
extension XCUIApplication {
    /// The number pad popover (iPad only): a popover with keyboard keys in it.
    var numberPadPopover: XCUIElement { popovers.containing(.key, identifier: nil).firstMatch }

    /// Types `text` into the focused number field: on the popover's keys on iPad, with
    /// `typeText` elsewhere. `XCUIKeyboardKey.delete` is the popover's "Delete" key.
    @MainActor
    func typeNumber(_ text: String, into field: XCUIElement,
                    file: StaticString = #filePath, line: UInt = #line) {
        let pad = numberPadPopover
        // The popover opens with the focus. Without it (iPhone, or a Mac keyboard connected
        // to the simulator) there is a docked keyboard or none, and plain typing is right.
        guard UIDevice.current.userInterfaceIdiom == .pad, pad.waitForExistence(timeout: 3) else {
            field.typeText(text)
            return
        }
        for character in text {
            let label = String(character) == XCUIKeyboardKey.delete.rawValue ? "Delete" : String(character)
            pad.keys[label].firstMatch.waitAndTap(file: file, line: line)
        }
    }

    /// Closes the iPad number pad popover if it is open, so that the next tap reaches its
    /// target. The tap goes to the focused field, the popover's anchor: the dismiss region
    /// takes it (and if it ever didn't, a tap on the focused field changes nothing).
    @MainActor
    func dismissNumberPadPopover(file: StaticString = #filePath, line: UInt = #line) {
        let pad = numberPadPopover
        guard pad.exists else { return }
        let focused = descendants(matching: .textField)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        // A coordinate tap: an element tap would refuse the field as covered (not hittable).
        let target = focused.exists ? focused : windows.firstMatch
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        pad.waitToDisappear(file: file, line: line)
    }

    /// Gets the iPad keyboard into its final place before a tap on a control *inside* a sheet
    /// (a Stepper) while a number field has the focus. Whatever the number was typed with, the
    /// next touch anywhere brings the docked on-screen keyboard back: after the number pad
    /// popover closes (iPadOS 27) or after `typeText` switched to hardware-keyboard mode
    /// (iPadOS 26, no popover). The form sheet slides up for that keyboard mid-touch, so the
    /// touch misses its target (a user taps "+" again). Here that touch goes to the focused
    /// field itself: the popover doesn't reopen and the text doesn't change; taps that wait
    /// for idle afterwards hit the settled layout. No-op on iPhone (docked keyboard).
    /// Toolbar buttons (✓, ✕) don't need this: `dismissNumberPadPopover` is enough there.
    @MainActor
    func settleKeyboardBeforeTapInSheet(file: StaticString = #filePath, line: UInt = #line) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let focused = descendants(matching: .textField)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists else { return }
        dismissNumberPadPopover(file: file, line: line)
        focused.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        keyboards.firstMatch.waitToAppear(file: file, line: line)
    }
}

/// One pixel of a screenshot, to tell a tinted (highlighted) background from a plain one.
enum ScreenshotPixel {
    /// RGBA of the pixel `inset` pixels in from the top-left corner.
    static func nearTopLeft(of image: UIImage, inset: Int = 4) -> [UInt8] {
        guard let cgImage = image.cgImage else { return [] }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            // Draw the image shifted so that the wanted pixel lands on the 1×1 context.
            context.draw(cgImage, in: CGRect(x: -inset, y: inset + 1 - cgImage.height,
                                             width: cgImage.width, height: cgImage.height))
            return true
        }
        return drawn ? pixel : []
    }
}

/// Contrast of the drawn content of a screenshot against its background (WCAG 2 formula).
/// The background is the top-left pixel; the result is the strongest contrast of any pixel
/// with it, so anti-aliased edges don't lower it. Used where colors matter (BUG-29).
enum ScreenshotContrast {
    static func strongest(in image: UIImage) -> Double {
        guard let cgImage = image.cgImage else { return 0 }
        let width = cgImage.width, height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, !pixels.isEmpty else { return 0 }
        func luminance(_ offset: Int) -> Double {
            func channel(_ value: UInt8) -> Double {
                let c = Double(value) / 255
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(pixels[offset]) + 0.7152 * channel(pixels[offset + 1])
                + 0.0722 * channel(pixels[offset + 2])
        }
        let background = luminance(0)
        var best = 1.0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let l = luminance(offset)
            let ratio = (max(l, background) + 0.05) / (min(l, background) + 0.05)
            best = max(best, ratio)
        }
        return best
    }
}

/// What a tap is expected to cause, for `XCUIElement.tap(until:)`.
enum TapOutcome {
    /// `element` exists (a screen's anchor: its navigation bar, a sheet's field, a dialog button).
    case appears(XCUIElement)
    /// `element` is gone (an archived / restored row, the list detail after Back).
    case disappears(XCUIElement)

    @MainActor
    var isMet: Bool {
        switch self {
        case .appears(let element): element.exists
        case .disappears(let element): !element.exists
        }
    }

    /// Waits up to `timeout` for the outcome; ends as soon as it is met.
    @MainActor
    func wait(timeout: TimeInterval) -> Bool {
        switch self {
        case .appears(let element): element.waitForExistence(timeout: timeout)
        case .disappears(let element): element.waitForNonExistence(timeout: timeout)
        }
    }

    @MainActor
    var summary: String {
        switch self {
        case .appears(let element): "\(element) appearing"
        case .disappears(let element): "\(element) disappearing"
        }
    }
}
