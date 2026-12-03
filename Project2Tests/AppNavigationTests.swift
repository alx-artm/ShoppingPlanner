//
//  AppNavigationTests.swift
//  Project2Tests
//
//  Spec 08 (AD-04, AD-05) and spec 01 DM-18 / spec 02 HM-10 / spec 03 LI-10:
//  the split-view selection, and deleting a list that is open in the detail
//  column only after that column has closed, so no view reads a deleted model.
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@MainActor
@Suite("AppNavigation", .tags(.navigation, .deletion))
struct AppNavigationTests {
    let f: StoreFixture
    let navigation = AppNavigation()
    init() throws { f = try StoreFixture() }

    func names() throws -> Set<String> {
        Set(try f.context.fetch(FetchDescriptor<ListModel>()).map(\.name))
    }

    // MARK: - Selection

    @Test("AD-03 selecting a list stores its uuid; isSelected follows it")
    func select() {
        let a = f.store.createList(name: "A")
        let b = f.store.createList(name: "B")
        #expect(navigation.selectedListID == nil)

        navigation.select(a)
        #expect(navigation.selectedListID == a.uuid)
        #expect(navigation.isSelected(a))
        #expect(!navigation.isSelected(b))

        navigation.select(b)
        #expect(navigation.isSelected(b))
        #expect(!navigation.isSelected(a))
    }

    @Test("RS-01 a new launch starts on Home: no list selected, nothing pushed in the sidebar")
    func newLaunchStartsOnHome() {
        // `ContentView` creates a fresh `AppNavigation` per scene and never restores it (D3 = C).
        let fresh = AppNavigation()
        #expect(fresh.selectedListID == nil)
        #expect(fresh.sidebarPath.isEmpty)
    }

    @Test("AD-04 a selection is kept while its list exists")
    func existingSelectionKept() {
        let a = f.store.createList(name: "A")
        let selected = AppNavigation(selectedListID: a.uuid)
        selected.dropSelectionIfMissing(existing: [a.uuid])
        #expect(selected.selectedListID == a.uuid)
    }

    @Test("AD-05 a selection pointing to a missing list is dropped (detail shows the placeholder)")
    func missingSelectionDropped() {
        let a = f.store.createList(name: "A")
        let stale = AppNavigation(selectedListID: UUID())
        stale.dropSelectionIfMissing(existing: [a.uuid])
        #expect(stale.selectedListID == nil)

        let none = AppNavigation()
        none.dropSelectionIfMissing(existing: [])
        #expect(none.selectedListID == nil)
    }

    // MARK: - DM-18 deleting the open list

    @Test("DM-18 the selected list is deleted only after the detail closes")
    func selectedListWaitsForDetail() throws {
        let a = f.store.createList(name: "A")
        f.store.createList(name: "B")
        navigation.select(a)

        navigation.requestDeletion(of: a, using: f.store)

        // Step 1: the detail is asked to close; the model is still alive for it.
        #expect(navigation.selectedListID == nil)
        #expect(try names() == ["A", "B"])
        #expect(a.name == "A", "the open screen can still read the list")

        // Step 2: the detail is gone → now it is deleted.
        navigation.detailDidClose(using: f.store)
        #expect(try names() == ["B"])
        #expect(f.store.lastErrorMessage == nil)
    }

    @Test("DM-18 a list that isn't open is deleted at once; the selection stays")
    func otherListDeletedImmediately() throws {
        let a = f.store.createList(name: "A")
        let b = f.store.createList(name: "B")
        navigation.select(a)

        navigation.requestDeletion(of: b, using: f.store)

        #expect(try names() == ["A"])
        #expect(navigation.selectedListID == a.uuid)

        // A later close of A's detail must not delete A.
        navigation.detailDidClose(using: f.store)
        #expect(try names() == ["A"])
    }

    @Test("DM-18 with nothing selected the list is deleted at once")
    func nothingSelected() throws {
        let a = f.store.createList(name: "A")
        navigation.requestDeletion(of: a, using: f.store)
        #expect(try names().isEmpty)
    }

    @Test("DM-18 closing the detail without a pending deletion deletes nothing")
    func closeWithoutPending() throws {
        let a = f.store.createList(name: "A")
        navigation.select(a)
        navigation.selectedListID = nil // back button
        navigation.detailDidClose(using: f.store)
        #expect(try names() == ["A"])
    }

    @Test("DM-18 the pending deletion runs once, even if detailDidClose is called again")
    func deletesOnce() throws {
        let (a, group) = f.makeGroup(listName: "A")
        f.addItem("Item", to: group)
        f.store.createList(name: "B")
        navigation.select(a)

        navigation.requestDeletion(of: a, using: f.store)
        navigation.detailDidClose(using: f.store)
        navigation.detailDidClose(using: f.store) // placeholder onAppear after the list's onDisappear

        #expect(try names() == ["B"])
        #expect(try f.count(GroupModel.self) == 0, "cascade (DM-08)")
        #expect(try f.count(ItemModel.self) == 0)
        #expect(f.store.lastErrorMessage == nil)
    }

    @Test("AD-05 after the deletion the selection can't point to the deleted list")
    func selectionAfterDeletion() throws {
        let a = f.store.createList(name: "A")
        let b = f.store.createList(name: "B")
        navigation.select(a)
        navigation.requestDeletion(of: a, using: f.store)
        navigation.detailDidClose(using: f.store)

        let ids = Set(try f.context.fetch(FetchDescriptor<ListModel>()).map(\.uuid))
        navigation.dropSelectionIfMissing(existing: ids)
        #expect(navigation.selectedListID == nil)

        navigation.select(b)
        navigation.dropSelectionIfMissing(existing: ids)
        #expect(navigation.selectedListID == b.uuid)
    }

    @Test("LI-10 deleting from List Info of a list that is open waits for the detail too")
    func deleteFromListInfo() throws {
        // ListInfoView calls requestDeletion in onDisappear (after the sheet is gone).
        let a = f.store.createList(name: "A")
        navigation.select(a)
        navigation.requestDeletion(of: a, using: f.store)
        #expect(try names() == ["A"])
        navigation.detailDidClose(using: f.store)
        #expect(try names().isEmpty)
    }

    // MARK: - Duplicate (spec 02 HM-39...HM-43)

    @Test("HM-39 Duplicate opens the copy and remembers it for the toast")
    func duplicateOpensCopy() throws {
        let eva = f.store.createList(name: "Eva")

        let copy = navigation.openDuplicate(of: eva, using: f.store)

        #expect(navigation.isSelected(copy))
        #expect(navigation.recentDuplicate?.copyID == copy.uuid)
        #expect(navigation.recentDuplicate?.originalName == "Eva")
        #expect(try names() == ["Eva", copy.name])
    }

    @Test("HM-42 Undo on iPhone: back to Home, the copy is deleted once its screen has closed")
    func undoFromHome() throws {
        let eva = f.store.createList(name: "Eva")
        let copy = navigation.openDuplicate(of: eva, using: f.store)

        navigation.undoDuplicate(copy, using: f.store)

        #expect(navigation.selectedListID == nil, "pop to Home / Archive")
        #expect(navigation.recentDuplicate == nil)
        #expect(navigation.pendingAction == .delete)
        #expect(try names() == ["Eva", copy.name], "DM-18: not while its screen is up")
        navigation.detailDidClose(using: f.store)
        #expect(try names() == ["Eva"])
    }

    @Test("HM-42 Undo on iPad: the list open before Duplicate comes back in the detail")
    func undoShowsPreviousList() throws {
        let alex = f.store.createList(name: "Alex")
        let eva = f.store.createList(name: "Eva")
        navigation.select(alex)
        let copy = navigation.openDuplicate(of: eva, using: f.store)

        navigation.undoDuplicate(copy, using: f.store)
        navigation.detailDidClose(using: f.store)

        #expect(navigation.selectedListID == alex.uuid)
        #expect(try names() == ["Alex", "Eva"])
    }

    @Test("HM-43 a new Duplicate replaces the toast; an old copy's Undo does nothing")
    func newDuplicateReplacesToast() throws {
        let eva = f.store.createList(name: "Eva")
        let first = navigation.openDuplicate(of: eva, using: f.store)
        let second = navigation.openDuplicate(of: eva, using: f.store)
        #expect(navigation.recentDuplicate?.copyID == second.uuid)

        navigation.undoDuplicate(first, using: f.store)
        #expect(navigation.isSelected(second))
        #expect(try f.context.fetch(FetchDescriptor<ListModel>()).count == 3)

        let id = try #require(navigation.recentDuplicate?.id)
        navigation.dismissDuplicateToast(id)
        #expect(navigation.recentDuplicate == nil, "the copy stays without Undo")
        #expect(try f.context.fetch(FetchDescriptor<ListModel>()).count == 3)
    }

    // MARK: - Duplicate toast lifetime (HM-41: state, not the copy screen's onDisappear)

    @Test("HM-41 leaving the copy (back, or another list on iPad) ends the toast; the copy stays",
          arguments: [false, true])
    func leavingCopyEndsToast(selectsAnotherList: Bool) throws {
        let alex = f.store.createList(name: "Alex")
        let eva = f.store.createList(name: "Eva")
        let copy = navigation.openDuplicate(of: eva, using: f.store)
        #expect(navigation.recentDuplicate != nil)

        if selectsAnotherList {
            navigation.selectedListID = alex.uuid // iPad sidebar: Home's selection binding
        } else {
            navigation.selectedListID = nil // iPhone back button
        }

        #expect(navigation.recentDuplicate == nil)
        #expect(navigation.pendingAction == nil)
        #expect(try names().contains(copy.name), "HM-43: the copy stays")
    }

    @Test("HM-41 the toast stays while the copy is still selected, whatever the views do")
    func toastStaysWhileCopySelected() throws {
        let eva = f.store.createList(name: "Eva")
        let copy = navigation.openDuplicate(of: eva, using: f.store)
        let id = try #require(navigation.recentDuplicate?.id)

        // The selection binding writes the same value again; the copy's screen being
        // rebuilt (onDisappear + onAppear) touches nothing here.
        navigation.selectedListID = copy.uuid
        navigation.select(copy)
        navigation.detailDidClose(using: f.store)

        #expect(navigation.recentDuplicate?.id == id)
        #expect(navigation.recentDuplicate?.copyID == copy.uuid)
    }

    @Test("HM-41 the toast also ends when the copy is archived or deleted from its screen")
    func archivingCopyEndsToast() throws {
        let eva = f.store.createList(name: "Eva")
        let copy = navigation.openDuplicate(of: eva, using: f.store)

        navigation.requestArchive(of: copy, using: f.store)

        #expect(navigation.recentDuplicate == nil)
        #expect(navigation.pendingAction == .archive)
    }

    @Test("HM-42 Undo still works after the toast survived a rebuild of the copy's screen")
    func undoAfterRebuild() throws {
        let eva = f.store.createList(name: "Eva")
        let copy = navigation.openDuplicate(of: eva, using: f.store)
        navigation.select(copy)
        navigation.detailDidClose(using: f.store)

        navigation.undoDuplicate(copy, using: f.store)
        #expect(navigation.selectedListID == nil)
        navigation.detailDidClose(using: f.store)
        #expect(try names() == ["Eva"])
    }

    @Test("HM-43 Duplicate from the open copy's ⋯ keeps the new toast")
    func duplicateOfCopyKeepsNewToast() throws {
        let eva = f.store.createList(name: "Eva")
        let first = navigation.openDuplicate(of: eva, using: f.store)
        let second = navigation.openDuplicate(of: first, using: f.store)

        #expect(navigation.isSelected(second))
        #expect(navigation.recentDuplicate?.copyID == second.uuid)
        #expect(navigation.recentDuplicate?.previousSelection == first.uuid)
    }
}
