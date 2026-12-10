//
//  ListFilterTests.swift
//  Project2Tests
//
//  Spec 16 §7 (S-2): search inside an open list. Which groups and items stay (SR-30, SR-31),
//  in which order and with bought items (SR-33), the stored collapse state (SR-32), a blank
//  query (SR-37), what a Home reveal clears (SR-20) and where Cancel scrolls back to (SR-36).
//

import Foundation
import Testing
@testable import Project2

@Suite("List filter", .tags(.search))
struct ListFilterTests {
    typealias GroupSource = SearchIndex.GroupSource
    typealias ItemSource = SearchIndex.ItemSource

    let kitchen = UUID(), bathroom = UUID(), garden = UUID()
    let kettle = UUID(), toaster = UUID(), paint = UUID()
    let towel = UUID(), wallPaint = UUID(), hose = UUID()

    /// Kitchen: Kettle, Toaster, Paint (bought) · Bathroom: Towel (note "kitchen towel?"),
    /// White paint (link to ikea.com) · Garden: Hose. Items are in list order: not bought first.
    var groups: [GroupSource] {
        [GroupSource(id: kitchen, name: "Kitchen", items: [
            ItemSource(id: kettle, name: "Kettle"),
            ItemSource(id: toaster, name: "Toaster"),
            ItemSource(id: paint, name: "Paint", isComplete: true),
         ]),
         GroupSource(id: bathroom, name: "Bathroom", items: [
            ItemSource(id: towel, name: "Towel", notes: "Like the kitchen towel?"),
            ItemSource(id: wallPaint, name: "White paint", host: "ikea.com"),
         ]),
         GroupSource(id: garden, name: "Garden", items: [
            ItemSource(id: hose, name: "Hose"),
         ])]
    }

    func filter(_ query: String) -> ListFilter? {
        ListFilter(groups: groups, query: query)
    }

    @Test("SR-37, SR-05 a blank query is not filtering", arguments: ["", "   ", " \n ", "-"])
    func blankQuery(query: String) {
        #expect(filter(query) == nil)
    }

    @Test("SR-30 only matching items and their groups stay")
    func itemMatch() throws {
        let filter = try #require(self.filter("toast"))
        #expect(filter.groups == [ListFilter.Group(id: kitchen, matchesName: false, itemIDs: [toaster])])
        #expect(filter.itemIDs(in: bathroom) == nil, "a group with no match is hidden")
    }

    @Test("SR-30 the item fields of SR-04: note and link host match too")
    func noteAndHost() throws {
        let byHost = try #require(self.filter("ikea"))
        #expect(byHost.groups.map(\.id) == [bathroom])
        #expect(byHost.itemIDs(in: bathroom) == [wallPaint])

        let byNote = try #require(self.filter("towel kitchen"))
        // The Kitchen group's name has "kitchen" but not "towel": only the towel matches.
        #expect(byNote.groups == [ListFilter.Group(id: bathroom, matchesName: false, itemIDs: [towel])])
    }

    @Test("SR-01 the same folding as Home: case and diacritics")
    func folding() throws {
        let filter = try #require(self.filter("KETTLÉ"))
        #expect(filter.itemIDs(in: kitchen) == [kettle])
    }

    @Test("SR-31 D-7 A: a group name match shows the whole group")
    func groupNameMatch() throws {
        let filter = try #require(self.filter("garden"))
        #expect(filter.groups == [ListFilter.Group(id: garden, matchesName: true, itemIDs: [hose])])

        // "kitchen" is the Kitchen group (all its items) and the towel's note.
        let kitchenFilter = try #require(self.filter("kitchen"))
        #expect(kitchenFilter.groups == [
            ListFilter.Group(id: kitchen, matchesName: true, itemIDs: [kettle, toaster, paint]),
            ListFilter.Group(id: bathroom, matchesName: false, itemIDs: [towel]),
        ])
    }

    @Test("SR-31 an empty group shows when its name matches")
    func emptyGroupNameMatch() throws {
        let empty = UUID()
        let filter = try #require(ListFilter(groups: [GroupSource(id: empty, name: "Hall", items: [])], query: "hall"))
        #expect(filter.groups == [ListFilter.Group(id: empty, matchesName: true, itemIDs: [])])
        #expect(!filter.isEmpty)
    }

    @Test("SR-33 bought items are included, after the not-bought ones, in list order")
    func boughtItemsIncluded() throws {
        let filter = try #require(self.filter("paint"))
        #expect(filter.groups == [
            ListFilter.Group(id: kitchen, matchesName: false, itemIDs: [paint]),
            ListFilter.Group(id: bathroom, matchesName: false, itemIDs: [wallPaint]),
        ])
    }

    @Test("SR-36 no match: the filter is empty")
    func noMatch() throws {
        let filter = try #require(self.filter("sofa"))
        #expect(filter.isEmpty)
    }

    @Test("SR-32 every visible group shows expanded while filtering; the stored state shows otherwise")
    func expansion() {
        #expect(ListFilter.showsExpanded(stored: false, isFiltering: true))
        #expect(ListFilter.showsExpanded(stored: true, isFiltering: true))
        #expect(!ListFilter.showsExpanded(stored: false, isFiltering: false), "collapsed again after Cancel")
        #expect(ListFilter.showsExpanded(stored: true, isFiltering: false))
    }

    @Test("SR-20 a reveal clears the list's search only when it hides the target")
    func hidesTarget() throws {
        let filter = try #require(self.filter("toast"))
        #expect(!filter.hides(.item(toaster)))
        #expect(!filter.hides(.group(kitchen)))
        #expect(filter.hides(.item(kettle)))
        #expect(filter.hides(.group(garden)))
    }

    @Test("SR-36 Cancel goes back to the topmost row that was on screen")
    func topmostVisible() {
        let outline = groups.map { ($0.id, $0.items.map(\.id)) }
        // Scrolled down: the Kitchen header is pinned while its last rows are on screen.
        #expect(ListFilter.topmostVisible(
            in: outline, visible: [.group(kitchen), .item(paint), .group(bathroom), .item(towel)]) == .item(paint))
        // A collapsed group at the top: its header.
        #expect(ListFilter.topmostVisible(
            in: outline, visible: [.group(bathroom), .group(garden), .item(hose)]) == .group(bathroom))
        #expect(ListFilter.topmostVisible(in: outline, visible: []) == nil)
    }
}

@MainActor
@Suite("⌘F request", .tags(.search))
struct FindRequestTests {
    @Test("SR-59 every ⌘F is a new request; a new window starts with none")
    func findRequests() {
        let navigation = AppNavigation()
        #expect(navigation.findRequests == 0)
        navigation.requestFind()
        navigation.requestFind()
        #expect(navigation.findRequests == 2)
        #expect(AppNavigation().findRequests == 0)
    }
}

@Suite("Reveal plan with the list's search", .tags(.search))
struct RevealPlanListSearchTests {
    let groupA = UUID(), milk = UUID(), bread = UUID()

    var groups: [RevealPlan.Group] {
        [RevealPlan.Group(id: groupA, isExpanded: true,
                          items: [.init(id: milk, isComplete: false), .init(id: bread, isComplete: false)])]
    }

    func filter(_ query: String) -> ListFilter? {
        ListFilter(groups: [SearchIndex.GroupSource(id: groupA, name: "Dairy", items: [
            SearchIndex.ItemSource(id: milk, name: "Milk"),
            SearchIndex.ItemSource(id: bread, name: "Bread"),
        ])], query: query)
    }

    @Test("SR-20 the list's search hides the target: it is cleared first")
    func clearsHidingSearch() {
        let plan = RevealPlan.make(for: RevealRequest(listID: UUID(), target: .item(bread), opensItem: false),
                                   groups: groups, showsCompleted: true, isCovered: false, filter: filter("milk"))
        #expect(plan?.clearsSearch == true)
    }

    @Test("SR-20 the target is in the filtered list, or there is no search: the search stays")
    func keepsSearch() {
        let request = RevealRequest(listID: UUID(), target: .item(milk), opensItem: false)
        #expect(RevealPlan.make(for: request, groups: groups, showsCompleted: true, isCovered: false,
                                filter: filter("milk"))?.clearsSearch == false)
        #expect(RevealPlan.make(for: request, groups: groups, showsCompleted: true, isCovered: false)?
            .clearsSearch == false)
    }
}
