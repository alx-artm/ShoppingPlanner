//
//  SearchResultsTests.swift
//  Project2Tests
//
//  Spec 16: what Home search finds and in which order. Fields per type (SR-04), items not
//  found through their group (SR-08), ranking and ties (SR-07), sections (SR-09), lists in
//  Home order (SR-10), bought items included (SR-13), the archive last (SR-14), deleted
//  models gone (SR-15), stable order for the same query (SR-73) and the index cache (SR-50).
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@MainActor
@Suite("Search results", .tags(.search))
struct SearchResultsTests {
    let f: StoreFixture
    init() throws { f = try StoreFixture() }

    func allLists() throws -> [ListModel] {
        var rng = SeededGenerator(seed: 16)
        return try f.context.fetch(FetchDescriptor<ListModel>()).shuffled(using: &rng)
    }

    func results(_ query: String) throws -> SearchResults {
        SearchResults(index: SearchIndex(lists: try allLists()), query: query)
    }

    // MARK: - SR-04 fields

    @Test("SR-04 an item matches by name, note and link host")
    func itemFields() throws {
        let (_, group) = f.makeGroup(listName: "Flat", groupName: "Living room")
        f.store.addItem(name: "Floor lamp", to: group)
        f.store.addItem(name: "Chair", to: group, notes: "white oak legs")
        f.store.addItem(name: "Shelf", to: group, urlString: "https://www.ikea.com/pl/en/p/billy?utm_source=x")

        #expect(try results("lamp").items.map(\.item.name) == ["Floor lamp"])
        #expect(try results("oak").items.map(\.item.name) == ["Chair"])
        #expect(try results("ikea").items.map(\.item.name) == ["Shelf"])
    }

    @Test("SR-04 not the link's path or query, not the page title, not price or quantity")
    func itemFieldsNotMatched() throws {
        let (_, group) = f.makeGroup(listName: "Flat", groupName: "Living room")
        let shelf = f.addItem("Shelf", to: group, quantity: 7, price: dec("129"))
        shelf.urlString = "https://www.ikea.com/pl/en/p/billy-bookcase?utm_source=newsletter"
        shelf.linkTitle = "BILLY Bookcase, white – IKEA"
        try f.context.save()

        for query in ["billy", "utm", "bookcase", "newsletter", "129", "7", "https", "www"] {
            #expect(try results(query).items.isEmpty, "\"\(query)\" must not match")
        }
    }

    @Test("SR-04 a list matches by name only, not budget or currency")
    func listFields() throws {
        f.store.createList(name: "Garden", budget: dec("500"), currencyCode: "EUR")
        #expect(try results("garden").lists.map(\.list.name) == ["Garden"])
        #expect(try results("500").lists.isEmpty)
        #expect(try results("eur").lists.isEmpty)
    }

    @Test("SR-12 an item matched only outside its name says where: the note wins over the host")
    func otherField() throws {
        let (_, group) = f.makeGroup()
        f.store.addItem(name: "Chair", to: group, notes: "ikea, oak")
        f.store.addItem(name: "Shelf", to: group, urlString: "https://ikea.com/shelf")
        f.store.addItem(name: "IKEA bag", to: group)

        let hits = try results("ikea").items
        #expect(hits.first { $0.item.name == "Chair" }?.otherField == .notes)
        #expect(hits.first { $0.item.name == "Shelf" }?.otherField == .host)
        #expect(hits.first { $0.item.name == "IKEA bag" }?.otherField == nil)
    }

    // MARK: - SR-08

    @Test("SR-08 an item is not found because its group or list is")
    func groupNameDoesNotReturnItems() throws {
        let (_, group) = f.makeGroup(listName: "Kitchen renovation", groupName: "Kitchen")
        f.store.addItem(name: "Scale", to: group)
        f.store.addItem(name: "Knife set", to: group)

        let found = try results("kitchen")
        #expect(found.lists.map(\.list.name) == ["Kitchen renovation"])
        #expect(found.groups.map(\.name) == ["Kitchen"])
        #expect(found.items.isEmpty)
    }

    @Test("SR-11 a group result knows its list and item count")
    func groupHit() throws {
        let (list, group) = f.makeGroup(listName: "Apartment", groupName: "Kitchen")
        for name in ["A", "B", "C"] { f.store.addItem(name: name, to: group) }

        let hit = try #require(try results("kitch").groups.first)
        #expect(hit.list.id == list.uuid)
        #expect(hit.list.name == "Apartment")
        #expect(hit.itemCount == 3)
    }

    // MARK: - SR-07 ranking

    @Test("SR-07 items: name prefix, word start, mid-word, then note or host only")
    func itemRanking() throws {
        let (_, group) = f.makeGroup()
        // Added in the reverse order of the expected ranking, so list order can't explain it.
        f.store.addItem(name: "Bag", to: group, notes: "for the lamp")
        f.store.addItem(name: "Clamps", to: group)
        f.store.addItem(name: "Floor lamp", to: group)
        f.store.addItem(name: "Lamp shade", to: group)

        #expect(try results("lamp").items.map(\.item.name) == ["Lamp shade", "Floor lamp", "Clamps", "Bag"])
    }

    @Test("SR-07, SR-13 ties: not bought before bought, then list, group and item order")
    func itemTies() throws {
        let alpha = f.store.createList(name: "Alpha", isPinned: true)
        f.clock.advance(by: 60)
        let beta = f.store.createList(name: "Beta")
        let alphaFirst = f.store.createGroup(name: "First", in: alpha)
        let alphaSecond = f.store.createGroup(name: "Second", in: alpha)
        let betaGroup = f.store.createGroup(name: "Only", in: beta)
        f.addItem("Lamp B2", to: betaGroup)
        f.addItem("Lamp A2", to: alphaSecond)
        let bought = f.addItem("Lamp A1 bought", to: alphaFirst)
        f.addItem("Lamp A1", to: alphaFirst)
        f.addItem("Lamp A1 later", to: alphaFirst)
        f.store.toggleComplete(bought)

        // Pinned Alpha comes before Beta (Home order), its first group before the second.
        // The bought one is still found (SR-13), after all not-bought ones of its rank.
        #expect(try results("lamp").items.map(\.item.name)
                == ["Lamp A1", "Lamp A1 later", "Lamp A2", "Lamp B2", "Lamp A1 bought"])
    }

    @Test("SR-07, SR-10 lists: rank, then Home order with pinned first")
    func listRanking() throws {
        f.store.createList(name: "Old garden")
        f.store.createList(name: "Gardening")
        f.store.createList(name: "Garden", isPinned: true)
        f.store.createList(name: "My garden", isPinned: true)

        // Prefix first (pinned Garden, then Gardening), then word start (pinned first).
        #expect(try results("garden").lists.map(\.list.name) == ["Garden", "Gardening", "My garden", "Old garden"])
    }

    @Test("SR-07 groups: rank, then list order and group order")
    func groupRanking() throws {
        let list = f.store.createList(name: "Flat")
        f.store.createGroup(name: "Small kitchen", in: list)
        f.store.createGroup(name: "Kitchen", in: list)
        f.store.createGroup(name: "Kitchenware", in: list)

        #expect(try results("kitchen").groups.map(\.name) == ["Kitchen", "Kitchenware", "Small kitchen"])
    }

    // MARK: - SR-09 sections

    @Test("SR-09 sections in fixed order; empty ones are left out; no match is empty")
    func sections() throws {
        let (list, group) = f.makeGroup(listName: "Lamps", groupName: "Lamp corner")
        f.addItem("Floor lamp", to: group)
        let archived = f.store.createList(name: "Old lamps")
        f.store.archiveList(archived)

        #expect(try results("lamp").sections == [.lists, .groups, .items, .archive])
        #expect(try results("floor").sections == [.items])
        #expect(try results("corner").sections == [.groups])
        #expect(try results("old").sections == [.archive])
        let none = try results("zzz")
        #expect(none.isEmpty && none.isSearching)
        _ = list
    }

    @Test("SR-05 a blank query is not a search and finds nothing")
    func blank() throws {
        f.store.createList(name: "Garden")
        let found = try results("   ")
        #expect(!found.isSearching)
        #expect(found.sections.isEmpty)
    }

    // MARK: - SR-14 archive

    @Test("SR-14 an archived list's lists, groups and items go to In Archive, never the type sections")
    func archiveRouting() throws {
        let (active, activeGroup) = f.makeGroup(listName: "Lamp shop", groupName: "Lamps")
        f.addItem("Desk lamp", to: activeGroup)
        let old = f.store.createList(name: "Lamp project")
        let oldGroup = f.store.createGroup(name: "Lamp parts", in: old)
        f.addItem("Lamp cable", to: oldGroup)
        f.store.archiveList(old)

        let found = try results("lamp")
        #expect(found.lists.map(\.list.name) == ["Lamp shop"])
        #expect(found.groups.map(\.name) == ["Lamps"])
        #expect(found.items.map(\.item.name) == ["Desk lamp"])
        #expect(found.archivedLists.map(\.list.name) == ["Lamp project"])
        #expect(found.archivedGroups.map(\.name) == ["Lamp parts"])
        #expect(found.archivedItems.map(\.item.name) == ["Lamp cable"])
        #expect(found.archivedItems.allSatisfy { $0.list.isArchived })
        #expect(found.sections.last == .archive, "In Archive is always last")
        _ = active
    }

    @Test("SR-14 archived lists in the section: newest archived first, as in the Archive (AR-15)")
    func archivedOrder() throws {
        let first = f.store.createList(name: "Trip 2024")
        let second = f.store.createList(name: "Trip 2025")
        f.store.archiveList(first)
        f.clock.advance(by: 60)
        f.store.archiveList(second)

        #expect(try results("trip").archivedLists.map(\.list.name) == ["Trip 2025", "Trip 2024"])
    }

    // MARK: - SR-15 data changes

    @Test("SR-15 a deleted item is not in the next result")
    func deletedItem() throws {
        let (_, group) = f.makeGroup()
        let lamp = f.addItem("Lamp", to: group)
        #expect(try results("lamp").items.count == 1)

        f.store.deleteItem(lamp)
        #expect(try results("lamp").items.isEmpty)
    }

    // MARK: - SR-73 stable order

    @Test("SR-73 the same query keeps the order after a toggle; a new query re-ranks")
    func stableOrder() throws {
        let (_, group) = f.makeGroup()
        let first = f.addItem("Milk", to: group)
        f.addItem("Milk chocolate", to: group)
        let before = try results("milk")
        #expect(before.items.map(\.item.name) == ["Milk", "Milk chocolate"])

        f.store.toggleComplete(first)
        let fresh = try results("milk")
        #expect(fresh.items.map(\.item.name) == ["Milk chocolate", "Milk"], "fresh ranking puts bought last")

        let kept = fresh.keepingOrder(of: before)
        #expect(kept.items.map(\.item.name) == ["Milk", "Milk chocolate"], "the ticked row stays in place")
        #expect(kept.items.first?.item.isComplete == true, "with its new state")

        let other = try results("milk ").keepingOrder(of: before)
        #expect(other.items.map(\.item.name) == ["Milk", "Milk chocolate"],
                "the same words are the same query")
        let narrower = try results("milk c").keepingOrder(of: before)
        #expect(narrower.items.map(\.item.name) == ["Milk chocolate"])
    }

    @Test("SR-73 a new match goes to the end of its section; a row that stops matching leaves")
    func stableOrderNewAndGone() throws {
        let (_, group) = f.makeGroup()
        f.addItem("Milk", to: group)
        let oat = f.addItem("Oat milk", to: group)
        let before = try results("milk")

        f.addItem("Milk powder", to: group) // would rank second on a fresh search
        f.store.renameItem(oat, to: "Oats")
        let kept = try results("milk").keepingOrder(of: before)
        #expect(kept.items.map(\.item.name) == ["Milk", "Milk powder"])
    }

    // MARK: - SR-50 index cache

    @Test("SR-50 the index is built once per data change, not per query")
    func cacheBuildsOncePerChange() throws {
        let (_, group) = f.makeGroup()
        let lamp = f.addItem("Lamp", to: group)
        let cache = SearchIndexCache()
        let lists = try allLists()

        for query in ["l", "la", "lam", "lamp"] {
            _ = SearchResults(index: cache.index(for: lists), query: query)
        }
        #expect(cache.buildCount == 1)
        #expect(!cache.isStale)

        f.store.renameItem(lamp, to: "Floor lamp")
        #expect(cache.isStale, "a changed name marks the index stale at once")
        let index = cache.index(for: lists)
        #expect(cache.buildCount == 2)
        #expect(index.items.map(\.source.name) == ["Floor lamp"])
    }

    @Test("SR-50 a new item, a toggle and a new list each make a new index")
    func cacheSeesInsertsAndToggles() throws {
        let (_, group) = f.makeGroup()
        let cache = SearchIndexCache()
        let lists = try allLists()
        _ = cache.index(for: lists)

        let lamp = f.addItem("Lamp", to: group)
        #expect(cache.index(for: lists).items.count == 1)

        f.store.toggleComplete(lamp)
        #expect(cache.index(for: lists).items.first?.source.isComplete == true)

        f.store.createList(name: "Garden")
        #expect(cache.index(for: try allLists()).lists.count == 2)
        #expect(cache.buildCount == 4)
    }
}
