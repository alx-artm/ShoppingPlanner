//
//  SearchCheckOffTests.swift
//  Project2Tests
//
//  Spec 16 S-3: ticking items off in Home search results. The tick goes through the same store
//  call as the list (SR-71), the rows keep their order while the query is the same (SR-73),
//  archived results can't be ticked (SR-78), and the VoiceOver texts are the list's (SR-76).
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@MainActor
@Suite("Search check-off", .tags(.search))
struct SearchCheckOffTests {
    let f: StoreFixture
    init() throws { f = try StoreFixture() }

    func results(_ query: String) throws -> SearchResults {
        SearchResults(index: SearchIndex(lists: try f.context.fetch(FetchDescriptor<ListModel>())), query: query)
    }

    func hit(_ name: String, query: String, archived: Bool = false) throws -> SearchResults.ItemHit {
        let found = try results(query)
        return try #require((archived ? found.archivedItems : found.items).first { $0.item.name == name })
    }

    // MARK: - SR-71 the same store call as the list

    @Test("SR-71 a tick from a result sets completedAt; another clears it")
    func toggleSetsAndClearsCompletedAt() throws {
        let (list, group) = f.makeGroup(listName: "Shop")
        let milk = f.addItem("Milk", to: group, price: dec("2.50"))
        f.addItem("Bread", to: group, price: dec("3"))
        f.clock.advance(by: 60)

        #expect(SearchCheckOff.toggle(try hit("Milk", query: "milk"), using: f.store))
        #expect(milk.isComplete)
        #expect(milk.completedAt == f.clock.now, "DM-16")
        #expect(list.summary.completedCount == 1)
        #expect(list.summary.bought == dec("2.50"), "the list's totals follow (SR-77)")
        #expect(f.store.lastErrorMessage == nil)

        #expect(SearchCheckOff.toggle(try hit("Milk", query: "milk"), using: f.store))
        #expect(!milk.isComplete)
        #expect(milk.completedAt == nil, "DM-16")
        #expect(list.summary.bought == 0)
    }

    @Test("SR-71 a result whose item was deleted meanwhile does nothing (SR-15)")
    func toggleDeletedItem() throws {
        let (_, group) = f.makeGroup()
        let milk = f.addItem("Milk", to: group)
        let stale = try hit("Milk", query: "milk")
        f.store.deleteItem(milk)

        #expect(!SearchCheckOff.toggle(stale, using: f.store))
        #expect(f.store.lastErrorMessage == nil)
    }

    // MARK: - SR-73 stable order

    @Test("SR-73 a tick keeps every row in place for the same query; a new query re-ranks")
    func stableOrderAfterTick() throws {
        let (_, group) = f.makeGroup()
        f.addItem("Milk", to: group)
        f.addItem("Milk chocolate", to: group)
        f.addItem("Oat milk", to: group)
        let cache = SearchIndexCache()
        let lists = try f.context.fetch(FetchDescriptor<ListModel>())
        let before = cache.results(for: lists, query: "milk")
        #expect(before.items.map(\.item.name) == ["Milk", "Milk chocolate", "Oat milk"])

        #expect(SearchCheckOff.toggle(try #require(before.items.first), using: f.store))
        let after = cache.results(for: lists, query: "milk")
        #expect(after.items.map(\.item.name) == ["Milk", "Milk chocolate", "Oat milk"], "nothing moves")
        #expect(after.items.first?.item.isComplete == true, "the row shows its new state")

        let reranked = cache.results(for: lists, query: "mil")
        #expect(reranked.items.map(\.item.name) == ["Milk chocolate", "Milk", "Oat milk"],
                "a new query puts bought after not bought (SR-07)")
    }

    // MARK: - SR-78 archived results

    @Test("SR-78 an archived list's result has no check action; an active one has")
    func archivedHasNoCheckAction() throws {
        let (active, activeGroup) = f.makeGroup(listName: "Now")
        f.addItem("Lamp", to: activeGroup)
        let (archived, archivedGroup) = f.makeGroup(listName: "Old flat")
        let oldLamp = f.addItem("Lamp", to: archivedGroup)
        f.store.archiveList(archived)

        #expect(SearchCheckOff.canToggle(try hit("Lamp", query: "lamp")))
        let archivedHit = try hit("Lamp", query: "lamp", archived: true)
        #expect(!SearchCheckOff.canToggle(archivedHit))
        #expect(!SearchCheckOff.toggle(archivedHit, using: f.store), "no tick through any path")
        #expect(!oldLamp.isComplete)
        #expect(!active.isArchived)
    }

    // MARK: - SR-76 VoiceOver texts

    @Test("SR-76 checkbox value and the row's action name, in English and Russian")
    func voiceOverTexts() throws {
        let en = try ListStatusTextTests.languageBundle("en")
        let ru = try ListStatusTextTests.languageBundle("ru")
        #expect(ItemCheckText.value(isComplete: true, bundle: en) == "Bought")
        #expect(ItemCheckText.value(isComplete: false, bundle: en) == "Not bought")
        #expect(ItemCheckText.toggleActionName(isComplete: false, bundle: en) == "Bought")
        #expect(ItemCheckText.toggleActionName(isComplete: true, bundle: en) == "Not Bought")
        #expect(ItemCheckText.value(isComplete: true, bundle: ru) == "Куплено")
        #expect(ItemCheckText.value(isComplete: false, bundle: ru) == "Не куплено")
        #expect(ItemCheckText.toggleActionName(isComplete: true, bundle: ru) == "Не куплено")
        // The row's value says "Bought" with the same word as the checkbox (LD-07e).
        #expect(ItemRowText.accessibilityValue(isComplete: true, isMustHave: false, bundle: en)
                == ItemCheckText.value(isComplete: true, bundle: en))
        #expect(ItemCheckText.toggleActionSymbol(isComplete: false) == "checkmark")
        #expect(ItemCheckText.toggleActionSymbol(isComplete: true) == "arrow.uturn.backward")
    }

    // MARK: - SR-80 the same "fully bought" moment

    @Test("SR-80 the last tick from a result makes the list fully bought, as a tick in the list does")
    func lastTickFromSearchCompletesList() throws {
        let (list, group) = f.makeGroup()
        let milk = f.addItem("Milk", to: group, price: dec("2"))
        let bread = f.addItem("Bread", to: group, price: dec("3"))
        f.store.toggleComplete(bread) // in the list

        #expect(SearchCheckOff.toggle(try hit("Milk", query: "milk"), using: f.store)) // in search
        #expect(milk.isComplete)
        #expect(list.summary.completedCount == list.summary.itemCount, "the list is fully bought")
    }
}
