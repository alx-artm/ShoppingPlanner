//
//  ReviewPromptTests.swift
//  Project2Tests
//
//  Spec 16 D-12: when the App Store review prompt may appear. The moments (a list fully
//  bought or archived, ≥ 3 items), the conditions (≥ 3 days since the first launch,
//  ≥ 14 days since the last prompt, once per version), what is remembered in UserDefaults,
//  `ReviewPrompter` (never in UI tests; the SR-80 deferral hook) and the store's reports.
//

import Foundation
import Testing
@testable import Project2

extension Tag {
    @Tag static var reviewPrompt: Self
}

private let day: TimeInterval = 24 * 60 * 60

// MARK: - Moments

@Suite("Review prompt moments (D-12)", .tags(.reviewPrompt))
struct ReviewMomentTests {
    @Test("checking the last item of a list with at least 3 items is a moment",
          arguments: [3, 4, 50])
    func fullyBought(count: Int) {
        #expect(ReviewMoment.afterToggle(isChecking: true, itemCount: count, completedCount: count) == .listFullyBought)
    }

    @Test("not a moment: fewer than 3 items, an item still unchecked, or an uncheck",
          arguments: [
            (true, 0, 0), (true, 1, 1), (true, 2, 2),
            (true, 3, 2), (true, 10, 9),
            (false, 3, 3), (false, 3, 2),
          ])
    func notFullyBought(isChecking: Bool, count: Int, completed: Int) {
        #expect(ReviewMoment.afterToggle(isChecking: isChecking, itemCount: count, completedCount: completed) == nil)
    }

    @Test("archiving a list is a moment from 3 items on", arguments: [(0, false), (2, false), (3, true), (12, true)])
    func archive(count: Int, isMoment: Bool) {
        #expect((ReviewMoment.afterArchive(itemCount: count) == .listArchived) == isMoment)
    }
}

// MARK: - Policy

@Suite("Review prompt conditions (D-12)", .tags(.reviewPrompt))
struct ReviewPromptPolicyTests {
    let policy = ReviewPromptPolicy()
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func allows(firstLaunch: Date? = nil, lastPrompt: Date? = nil, lastVersion: String? = nil,
                        now: Date, version: String = "1.1") -> Bool {
        policy.allowsPrompt(history: ReviewPromptHistory(firstLaunch: firstLaunch, lastPrompt: lastPrompt,
                                                         lastPromptVersion: lastVersion),
                            now: now, appVersion: version)
    }

    @Test("the defaults are D-12's numbers")
    func numbers() {
        #expect(policy.minimumItemCount == 3)
        #expect(policy.minimumDaysSinceFirstLaunch == 3)
        #expect(policy.minimumDaysBetweenPrompts == 14)
    }

    @Test("at least 3 days after the first launch: not a second earlier")
    func daysSinceFirstLaunch() {
        #expect(!allows(firstLaunch: start, now: start))
        #expect(!allows(firstLaunch: start, now: start.addingTimeInterval(3 * day - 1)))
        #expect(allows(firstLaunch: start, now: start.addingTimeInterval(3 * day)))
        #expect(allows(firstLaunch: start, now: start.addingTimeInterval(400 * day)))
    }

    @Test("no recorded first launch, or a clock moved back before it: never")
    func unknownOrBackwardClock() {
        #expect(!allows(firstLaunch: nil, now: start.addingTimeInterval(100 * day)))
        #expect(!allows(firstLaunch: start, now: start.addingTimeInterval(-day)))
    }

    @Test("at least 14 days after the last prompt: not a second earlier")
    func daysBetweenPrompts() {
        let first = start.addingTimeInterval(-100 * day)
        #expect(!allows(firstLaunch: first, lastPrompt: start, lastVersion: "1.0", now: start))
        #expect(!allows(firstLaunch: first, lastPrompt: start, lastVersion: "1.0",
                        now: start.addingTimeInterval(14 * day - 1)))
        #expect(allows(firstLaunch: first, lastPrompt: start, lastVersion: "1.0",
                       now: start.addingTimeInterval(14 * day)))
    }

    @Test("a last prompt in the future (clock moved back) blocks the prompt")
    func lastPromptInTheFuture() {
        let first = start.addingTimeInterval(-100 * day)
        #expect(!allows(firstLaunch: first, lastPrompt: start.addingTimeInterval(day), lastVersion: "1.0", now: start))
    }

    @Test("at most once per app version, however long ago")
    func oncePerVersion() {
        let first = start.addingTimeInterval(-400 * day)
        let lastPrompt = start.addingTimeInterval(-300 * day)
        #expect(!allows(firstLaunch: first, lastPrompt: lastPrompt, lastVersion: "1.1", now: start, version: "1.1"))
        #expect(allows(firstLaunch: first, lastPrompt: lastPrompt, lastVersion: "1.1", now: start, version: "1.1.1"))
        #expect(allows(firstLaunch: first, lastPrompt: lastPrompt, lastVersion: "1.0.1", now: start, version: "1.1"))
    }

    @Test("never prompted before: only the first launch counts")
    func neverPrompted() {
        #expect(allows(firstLaunch: start.addingTimeInterval(-5 * day), now: start))
    }
}

// MARK: - State and prompter

@MainActor
@Suite("Review prompter (D-12, SR-80)", .tags(.reviewPrompt))
struct ReviewPrompterTests {
    private let suiteName = "ReviewPrompterTests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let clock = TestClock()

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    private func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private var state: ReviewPromptState { ReviewPromptState(defaults: defaults) }

    private func prompter(isEnabled: Bool = true, version: String = "1.1") -> ReviewPrompter {
        ReviewPrompter(state: state, isEnabled: isEnabled, appVersion: version, now: { [clock] in clock.now })
    }

    @Test("the first launch is recorded once; later launches keep its date")
    func firstLaunchIsKept() {
        defer { cleanUp() }
        let launchDay = clock.now
        _ = prompter()
        clock.advance(by: 5 * day)
        _ = prompter()
        #expect(state.history.firstLaunch == launchDay)
    }

    @Test("never at launch: a new process starts with nothing due, even when eligible")
    func notDueAtLaunch() {
        defer { cleanUp() }
        _ = prompter()
        clock.advance(by: 30 * day)
        #expect(!prompter().isDue)
    }

    @Test("a moment in the first 3 days is ignored; after them it makes the prompt due")
    func dueAfterThreeDays() {
        defer { cleanUp() }
        let prompter = prompter()
        prompter.note(.listFullyBought)
        #expect(!prompter.isDue)
        clock.advance(by: 3 * day)
        prompter.note(.listArchived)
        #expect(prompter.isDue)
        #expect(prompter.shouldPrompt)
    }

    @Test("after the prompt: remembered with its version, and not again in this version")
    func recordsThePrompt() {
        defer { cleanUp() }
        let prompter = prompter()
        clock.advance(by: 3 * day)
        prompter.note(.listFullyBought)
        prompter.didPrompt()
        #expect(!prompter.isDue)
        #expect(state.history.lastPrompt == clock.now)
        #expect(state.history.lastPromptVersion == "1.1")

        clock.advance(by: 100 * day)
        prompter.note(.listFullyBought)
        #expect(!prompter.isDue)
    }

    @Test("a new version may ask again, 14 days after the last prompt")
    func newVersionAfterFourteenDays() {
        defer { cleanUp() }
        let old = prompter(version: "1.1")
        clock.advance(by: 3 * day)
        old.note(.listFullyBought)
        old.didPrompt()

        let new = prompter(version: "1.2")
        clock.advance(by: 13 * day)
        new.note(.listFullyBought)
        #expect(!new.isDue)
        clock.advance(by: day)
        new.note(.listFullyBought)
        #expect(new.isDue)
    }

    @Test("skipped (the UI never calmed down): nothing recorded, a later moment can ask")
    func skipRecordsNothing() {
        defer { cleanUp() }
        let prompter = prompter()
        clock.advance(by: 3 * day)
        prompter.note(.listFullyBought)
        prompter.skip()
        #expect(!prompter.isDue)
        #expect(state.history.lastPrompt == nil)
        prompter.note(.listArchived)
        #expect(prompter.isDue)
    }

    @Test("didPrompt without a due prompt records nothing")
    func didPromptWithoutMoment() {
        defer { cleanUp() }
        let prompter = prompter()
        prompter.didPrompt()
        #expect(state.history.lastPrompt == nil)
    }

    @Test("disabled (UI tests, unit test host): never due, nothing written")
    func disabled() {
        defer { cleanUp() }
        let prompter = prompter(isEnabled: false)
        clock.advance(by: 30 * day)
        prompter.note(.listFullyBought)
        #expect(!prompter.isDue)
        #expect(state.history == ReviewPromptHistory())
    }

    @Test("SR-80: while deferred a due prompt waits, and is shown once the deferral ends")
    func deferral() {
        defer { cleanUp() }
        let prompter = prompter()
        clock.advance(by: 3 * day)
        prompter.isDeferred = true
        prompter.note(.listFullyBought)
        #expect(prompter.isDue)
        #expect(!prompter.shouldPrompt)
        prompter.isDeferred = false
        #expect(prompter.shouldPrompt)
    }
}

// MARK: - Store reports

@MainActor
@Suite("Review prompt moments from the store (D-12)", .tags(.reviewPrompt))
struct ReviewMomentStoreTests {
    let fixture: StoreFixture
    /// Every moment the store reported, in order.
    let reported = MomentLog()

    init() throws {
        fixture = try StoreFixture()
        fixture.store.onReviewMoment = { [reported] in reported.moments.append($0) }
    }

    @MainActor final class MomentLog {
        var moments: [ReviewMoment] = []
    }

    @Test("checking the last of 3 items reports one 'fully bought'; unchecking and rechecking reports again")
    func fullyBought() {
        let (_, group) = fixture.makeGroup()
        let items = ["Milk", "Bread", "Eggs"].map { fixture.addItem($0, to: group) }
        fixture.store.toggleComplete(items[0])
        fixture.store.toggleComplete(items[1])
        #expect(reported.moments.isEmpty)
        fixture.store.toggleComplete(items[2])
        #expect(reported.moments == [.listFullyBought])

        fixture.store.toggleComplete(items[2])
        #expect(reported.moments == [.listFullyBought])
        fixture.store.toggleComplete(items[2])
        #expect(reported.moments == [.listFullyBought, .listFullyBought])
    }

    @Test("items of every group count; 2 items are not enough")
    func countsTheWholeList() {
        let (list, first) = fixture.makeGroup()
        let second = fixture.store.createGroup(name: "Second", in: list)
        let a = fixture.addItem("A", to: first)
        let b = fixture.addItem("B", to: second)
        fixture.store.toggleComplete(a)
        fixture.store.toggleComplete(b)
        #expect(reported.moments.isEmpty)

        let c = fixture.addItem("C", to: second)
        fixture.store.toggleComplete(c)
        #expect(reported.moments == [.listFullyBought])
    }

    @Test("archiving a list with 3 items reports; with 2 items, or archiving again, doesn't")
    func archive() {
        let (small, smallGroup) = fixture.makeGroup(listName: "Small")
        fixture.addItem("A", to: smallGroup)
        fixture.addItem("B", to: smallGroup)
        fixture.store.archiveList(small)
        #expect(reported.moments.isEmpty)

        let (big, bigGroup) = fixture.makeGroup(listName: "Big")
        for name in ["A", "B", "C"] { fixture.addItem(name, to: bigGroup) }
        fixture.store.archiveList(big)
        fixture.store.archiveList(big)
        #expect(reported.moments == [.listArchived])
    }
}
