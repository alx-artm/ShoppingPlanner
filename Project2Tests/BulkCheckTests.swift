//
//  BulkCheckTests.swift
//  Project2Tests
//
//  Spec 17 (bulk check-off): group ⋯ "Mark All Bought" / "Uncheck All", list ⋯ "Uncheck All".
//  The store operations, their Undo, ordering and totals afterwards (BC-01...BC-10), when the
//  menus offer them (BC-11...BC-13) and the toast text. The screen itself is covered by
//  BulkCheckUITests (BC-14).
//

import Foundation
import Testing
@testable import Project2

@Suite("Bulk check-off (spec 17)")
@MainActor
struct BulkCheckTests {

    /// A list with two groups: Rooms (A, B bought, C) and Shops (D bought, E).
    /// The clock moves on after every check, so each bought item has its own `completedAt`.
    @MainActor
    private struct Setup {
        let fixture: StoreFixture
        let list: ListModel
        let rooms: GroupModel
        let shops: GroupModel

        var store: PlannerStore { fixture.store }

        init() throws {
            fixture = try StoreFixture()
            let (list, rooms) = fixture.makeGroup(groupName: "Rooms")
            self.list = list
            self.rooms = rooms
            shops = fixture.store.createGroup(name: "Shops", in: list)
            fixture.addItem("A", to: rooms, price: 10)
            let b = fixture.addItem("B", to: rooms, quantity: 2, price: 5)
            fixture.addItem("C", to: rooms, price: 20)
            let d = fixture.addItem("D", to: shops, price: 7)
            fixture.addItem("E", to: shops, price: 3)
            fixture.clock.advance(by: 60)
            fixture.store.toggleComplete(b)
            fixture.clock.advance(by: 60)
            fixture.store.toggleComplete(d)
            fixture.clock.advance(by: 60)
        }

        func item(_ name: String) throws -> ItemModel {
            try #require(list.allItems.first { $0.name == name })
        }
    }

    // MARK: - Store (BC-01...BC-10)

    @Test("BC-01: Mark All Bought gives the not-bought items one completedAt; bought ones keep theirs")
    func markAllBoughtSharesOneDate() throws {
        let s = try Setup()
        let boughtBefore = try #require(try s.item("B").completedAt)

        let change = s.store.markAllBought(in: s.rooms)

        let now = s.fixture.clock.now
        #expect(try s.item("A").isComplete && s.item("A").completedAt == now)
        #expect(try s.item("C").isComplete && s.item("C").completedAt == now)
        #expect(try s.item("B").completedAt == boughtBefore)
        #expect(change.kind == .markedBought)
        #expect(change.count == 2)
    }

    @Test("BC-02: Mark All Bought leaves other groups and every other field alone")
    func markAllBoughtTouchesNothingElse() throws {
        let s = try Setup()
        let other = s.store.createList(name: "Other")
        let otherGroup = s.store.createGroup(name: "G", in: other)
        let stranger = s.fixture.addItem("Z", to: otherGroup, price: 1)
        let a = try s.item("A")
        a.notes = "note"
        a.urlString = "https://example.com"
        s.store.toggleMustHave(a)
        let before = (a.price, a.quantity, a.notes, a.urlString, a.isMustHave, a.sortIndex)

        s.store.markAllBought(in: s.rooms)

        #expect((a.price, a.quantity, a.notes, a.urlString, a.isMustHave, a.sortIndex) == before)
        #expect(try !s.item("E").isComplete)
        #expect(try s.item("D").isComplete)
        #expect(!stranger.isComplete)
    }

    @Test("BC-03: Uncheck All on a list clears every bought item of every group")
    func uncheckAllInList() throws {
        let s = try Setup()

        let bought: Set = [try s.item("B").uuid, try s.item("D").uuid]

        let change = s.store.uncheckAll(in: s.list)

        #expect(s.list.allItems.allSatisfy { !$0.isComplete && $0.completedAt == nil })
        #expect(change.kind == .unchecked)
        #expect(Set(change.previous.keys) == bought)
    }

    @Test("BC-04: Uncheck All on a group clears that group only")
    func uncheckAllInGroup() throws {
        let s = try Setup()
        s.store.markAllBought(in: s.rooms)

        let change = s.store.uncheckAll(in: s.rooms)

        #expect(s.rooms.items?.allSatisfy { !$0.isComplete && $0.completedAt == nil } == true)
        #expect(try s.item("D").isComplete)
        #expect(change.count == 3)
    }

    @Test("BC-05: after Mark All Bought the earlier bought come first, the new ones in planned order")
    func orderingAfterMarkAllBought() throws {
        let s = try Setup()
        // Planned order C, A: the new ones must follow it, not their creation order.
        s.store.moveItems(in: s.rooms, fromOffsets: [1], toOffset: 0)
        #expect(s.rooms.incompleteItems.map(\.name) == ["C", "A"])

        s.store.markAllBought(in: s.rooms)

        #expect(s.rooms.sortedItems.map(\.name) == ["B", "C", "A"])
    }

    @Test("BC-06: after Uncheck All the items are back in their planned places")
    func orderingAfterUncheckAll() throws {
        let s = try Setup()
        s.store.markAllBought(in: s.rooms)

        s.store.uncheckAll(in: s.list)

        #expect(s.rooms.sortedItems.map(\.name) == ["A", "B", "C"])
        #expect(s.shops.sortedItems.map(\.name) == ["D", "E"])
    }

    @Test("BC-07: the change holds only the changed items with their previous state")
    func changeHoldsPreviousState() throws {
        let s = try Setup()
        let a = try s.item("A")
        let b = try s.item("B")

        let change = s.store.markAllBought(in: s.rooms)

        #expect(change.previous[a.uuid] == .init(isComplete: false, completedAt: nil))
        #expect(change.previous[b.uuid] == nil, "already bought: not changed")
    }

    @Test("BC-07: nothing to change gives an empty change and no save")
    func noOpDoesNotSave() throws {
        let s = try Setup()
        s.store.markAllBought(in: s.rooms)
        #expect(!s.fixture.context.hasChanges)

        let again = s.store.markAllBought(in: s.rooms)
        let empty = s.store.createGroup(name: "Empty", in: s.list)
        let none = s.store.uncheckAll(in: empty)

        #expect(again.isEmpty)
        #expect(none.isEmpty)
        #expect(!s.fixture.context.hasChanges)
        #expect(s.store.lastErrorMessage == nil)
    }

    @Test("BC-08: Undo restores the exact previous state and skips a deleted item")
    func undoRestoresExactly() throws {
        let s = try Setup()
        let bDate = try s.item("B").completedAt
        let dDate = try s.item("D").completedAt
        let change = s.store.uncheckAll(in: s.list)
        s.store.deleteItem(try s.item("D"))

        s.store.undo(change)

        #expect(try s.item("B").isComplete && s.item("B").completedAt == bDate)
        #expect(dDate != nil)
        #expect(try !s.item("A").isComplete && s.item("A").completedAt == nil)
        #expect(s.list.allItems.count == 4)
        #expect(!s.fixture.context.hasChanges, "saved in one go")
        #expect(s.store.lastErrorMessage == nil)
    }

    @Test("BC-08: Undo of Mark All Bought returns the items to not bought")
    func undoMarkAllBought() throws {
        let s = try Setup()
        let change = s.store.markAllBought(in: s.rooms)

        s.store.undo(change)

        #expect(s.rooms.incompleteItems.map(\.name) == ["A", "C"])
        #expect(try s.item("A").completedAt == nil)
    }

    @Test("BC-09: one bulk operation is saved at once")
    func savedInOneGo() throws {
        let s = try Setup()

        s.store.markAllBought(in: s.rooms)

        #expect(!s.fixture.context.hasChanges)
        #expect(s.store.lastErrorMessage == nil)
    }

    @Test("BC-10: totals follow Mark All Bought, its Undo and Uncheck All")
    func budgetFollows() throws {
        let s = try Setup()
        let before = s.list.summary
        #expect(before.planned == 50)
        #expect(before.bought == 17)

        let change = s.store.markAllBought(in: s.rooms)
        #expect(s.list.summary.bought == dec("47"), "B 10 + D 7 before, + A 10 + C 20")

        s.store.undo(change)
        #expect(s.list.summary == before)

        s.store.uncheckAll(in: s.list)
        #expect(s.list.summary.bought == 0)
        #expect(s.list.summary.toBuy == s.list.summary.planned)
    }

    // MARK: - Menus (BC-11...BC-13)

    @Test("BC-11: the group item depends on the group's state",
          arguments: [
            ([Bool](), nil),
            ([false, true], GroupBulkAction.markAllBought),
            ([true, true], .uncheckAll),
            ([false, false], .markAllBought),
          ] as [([Bool], GroupBulkAction?)])
    func groupAction(states: [Bool], expected: GroupBulkAction?) {
        #expect(GroupBulkAction.for(completionStates: states) == expected)
    }

    @Test("BC-11: a group model gives the same answer as its items")
    func groupActionForModel() throws {
        let s = try Setup()
        #expect(GroupBulkAction.for(s.rooms) == .markAllBought)
        s.store.markAllBought(in: s.rooms)
        #expect(GroupBulkAction.for(s.rooms) == .uncheckAll)
        #expect(GroupBulkAction.for(s.store.createGroup(name: "Empty", in: s.list)) == nil)
    }

    @Test("BC-12: list ⋯ offers Uncheck All only when something is bought")
    func listUncheckAllVisibility() throws {
        let s = try Setup()
        #expect(BulkCheckMenu.showsListUncheckAll(for: s.list, isFiltering: false, isReordering: false))
        s.store.uncheckAll(in: s.list)
        #expect(!BulkCheckMenu.showsListUncheckAll(for: s.list, isFiltering: false, isReordering: false))
    }

    @Test("BC-13: both items are hidden while the list's search filters or Reorder Items is on")
    func hiddenWhileFilteringOrReordering() {
        for (filtering, reordering) in [(true, false), (false, true), (true, true)] {
            #expect(BulkCheckMenu.groupAction(completionStates: [false], isFiltering: filtering,
                                              isReordering: reordering) == nil)
            #expect(!BulkCheckMenu.showsListUncheckAll(hasBoughtItems: true, isFiltering: filtering,
                                                       isReordering: reordering))
        }
        #expect(BulkCheckMenu.groupAction(completionStates: [false], isFiltering: false,
                                          isReordering: false) == .markAllBought)
    }

    // MARK: - Text (BC-23)

    @Test("Toast text uses plural forms", .englishUI)
    func toastText() {
        #expect(BulkCheckText.message(kind: .markedBought, count: 1) == "1 item marked bought")
        #expect(BulkCheckText.message(kind: .markedBought, count: 5) == "5 items marked bought")
        #expect(BulkCheckText.message(kind: .unchecked, count: 1) == "1 item unchecked")
        #expect(BulkCheckText.message(kind: .unchecked, count: 2) == "2 items unchecked")
        #expect(GroupBulkAction.markAllBought.title == "Mark All Bought")
        #expect(GroupBulkAction.uncheckAll.title == "Uncheck All")
    }
}
