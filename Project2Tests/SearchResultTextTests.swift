//
//  SearchResultTextTests.swift
//  Project2Tests
//
//  Spec 16: the texts of Home result rows (SR-11, SR-12, SR-14, SR-53), and the results Home
//  shows between keystrokes (SR-50, SR-73).
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@Suite("Search result texts", .tags(.search))
struct SearchResultTextTests {

    @Test("SR-12 a short note is shown whole, without ellipses")
    func shortNote() {
        #expect(SearchResultText.noteExcerpt("white oak legs", query: "oak") == "white oak legs")
    }

    @Test("SR-12 a long note: about 40 characters around the first match, ellipses where cut")
    func longNote() throws {
        let notes = "Ask in the shop about delivery to the second floor, check the white oak legs, "
            + "and keep the receipt for the warranty in the folder"
        let excerpt = try #require(SearchResultText.noteExcerpt(notes, query: "oak"))
        #expect(excerpt.hasPrefix("…"))
        #expect(excerpt.hasSuffix("…"))
        #expect(excerpt.contains("white oak legs"))
        #expect(excerpt.count <= SearchResultText.noteExcerptLength + 2)
    }

    @Test("SR-12 a match at the start is not cut in front; line breaks become spaces")
    func noteStartAndLines() {
        #expect(SearchResultText.noteExcerpt("Oak\nlegs", query: "oak") == "Oak legs")
        let long = "Oak legs, " + String(repeating: "x", count: 60)
        let excerpt = SearchResultText.noteExcerpt(long, query: "oak")
        #expect(excerpt?.hasPrefix("Oak") == true)
        #expect(excerpt?.hasSuffix("…") == true)
    }

    @Test("SR-12 no query word in the note: no excerpt")
    func noMatch() {
        #expect(SearchResultText.noteExcerpt("pine", query: "oak") == nil)
    }

    @Test("SR-12 the item subtitle is list › group")
    func itemSubtitle() {
        #expect(SearchResultText.itemSubtitle(listName: "Apartment", groupName: "Kitchen") == "Apartment › Kitchen")
    }

    @Test("SR-11, SR-53 group subtitle and VoiceOver label (English UI)", .englishUI)
    func groupTexts() {
        #expect(SearchResultText.groupSubtitle(listName: "Apartment", itemCount: 12) == "Apartment · 12 items")
        #expect(SearchResultText.groupSubtitle(listName: "Apartment", itemCount: 1) == "Apartment · 1 item")
        let hit = SearchResults.GroupHit(id: UUID(), name: "Kitchen",
                                         list: .init(id: UUID(), name: "Apartment"), itemCount: 12, rank: .namePrefix)
        #expect(SearchResultText.groupAccessibilityLabel(hit) == "Group, Kitchen, in Apartment, 12 items")
    }

    @Test("SR-14, SR-53 an archived result says so (English UI)", .englishUI)
    func archivedTexts() {
        #expect(SearchResultText.archivedSubtitle("Trip › Beach") == "Trip › Beach · Archived")
        let hit = SearchResults.ItemHit(
            item: .init(id: UUID(), name: "Lamp", lineTotal: dec("129")),
            list: .init(id: UUID(), name: "Flat", currencyCode: "USD", isArchived: true),
            groupID: UUID(), groupName: "Living room", rank: .namePrefix, otherField: nil)
        #expect(SearchResultText.itemAccessibilityLabel(hit, locale: Locale(identifier: "en_US"))
                == "Lamp, in Flat, Living room, $129, Archived")
    }
}

@MainActor
@Suite("Search results on Home", .tags(.search))
struct HomeSearchResultsTests {
    let f: StoreFixture
    init() throws { f = try StoreFixture() }

    @Test("SR-50 the same query over unchanged data is not matched again")
    func sameQueryIsCached() throws {
        let (_, group) = f.makeGroup()
        f.addItem("Lamp", to: group)
        let cache = SearchIndexCache()
        let lists = try f.context.fetch(FetchDescriptor<ListModel>())

        let first = cache.results(for: lists, query: "lamp")
        let second = cache.results(for: lists, query: "lamp")
        #expect(first == second)
        #expect(cache.buildCount == 1)
        #expect(!cache.results(for: lists, query: "  ").isSearching, "SR-05 blank is not a search")
    }

    @Test("SR-73 a toggle under the same query keeps the rows where they were")
    func toggleKeepsOrder() throws {
        let (_, group) = f.makeGroup()
        let milk = f.addItem("Milk", to: group)
        f.addItem("Milk chocolate", to: group)
        let cache = SearchIndexCache()
        let lists = try f.context.fetch(FetchDescriptor<ListModel>())
        #expect(cache.results(for: lists, query: "milk").items.map(\.item.name) == ["Milk", "Milk chocolate"])

        f.store.toggleComplete(milk)
        let after = cache.results(for: lists, query: "milk")
        #expect(after.items.map(\.item.name) == ["Milk", "Milk chocolate"])
        #expect(after.items.first?.item.isComplete == true)

        // A new query ranks afresh: bought last.
        _ = cache.results(for: lists, query: "mil")
        #expect(cache.results(for: lists, query: "milk").items.map(\.item.name) == ["Milk chocolate", "Milk"])
    }
}
