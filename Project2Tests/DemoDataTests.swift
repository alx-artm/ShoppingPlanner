//
//  DemoDataTests.swift
//  Project2Tests
//
//  Spec 13 §5.4: the App Store screenshot data (`DemoData`, `-UITestsDemoData`). The frames
//  promise what these check: three pinned lists, an over-budget renovation with 3 must-haves,
//  a trip in euros, the same dollar amounts in Russian (no roubles), and an archived list for
//  the Archive row.
//  Spec 18 §2.3 (DD-1…DD-7, the 1.1 media): evergreen names, a renovation partly bought, and
//  the search queries of S4 and App Preview video B with the results the storyboard needs.
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@MainActor
@Suite("App Store demo data")
struct DemoDataTests {
    let container: ModelContainer
    init() throws { container = try Persistence.makeInMemoryContainer() }

    func populate(_ language: DemoData.Language) throws -> DemoData.Lists {
        try DemoData.populate(container.mainContext, language: language)
    }

    @Test("Home: 3 pinned, 3 others, 1 archived, in the spec's order", arguments: [DemoData.Language.en, .ru])
    func homeSections(language: DemoData.Language) throws {
        let lists = try populate(language)
        let sections = HomeSections(lists: lists.all, query: "")
        #expect(sections.pinned.map(\.uuid) == [lists.gifts, lists.renovation, lists.trip].map(\.uuid))
        #expect(sections.others.map(\.uuid) == [lists.groceries, lists.moving, lists.school].map(\.uuid))
        #expect(sections.archivedCount == 1)
        #expect(lists.birthday.isArchived)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ListModel>()) == 7)
    }

    @Test("-UITestsDemoDataNoArchive (S1, SM-04): no archived list left, the rest untouched")
    func withoutArchive() throws {
        let lists = try populate(.en)
        try DemoData.removeArchived(lists, from: container.mainContext)
        let remaining = try container.mainContext.fetch(FetchDescriptor<ListModel>())
        let sections = HomeSections(lists: remaining, query: "")
        #expect(sections.archivedCount == 0)
        #expect(sections.pinned.map(\.uuid) == [lists.gifts, lists.renovation, lists.trip].map(\.uuid))
        #expect(sections.others.map(\.uuid) == [lists.groceries, lists.moving, lists.school].map(\.uuid))
        #expect(try container.mainContext.fetchCount(FetchDescriptor<GroupModel>())
            == remaining.reduce(0) { $0 + ($1.groups?.count ?? 0) })
    }

    @Test("Currencies: US dollars, the trip in euros, in both languages (no roubles)")
    func currencies() throws {
        let english = try populate(.en)
        #expect(english.all.filter { $0 !== english.trip }.allSatisfy { $0.currencyCode == "USD" })
        #expect(english.trip.currencyCode == "EUR")

        // Its own container, kept alive: a context stops working without it.
        let russianContainer = try Persistence.makeInMemoryContainer()
        let russian = try DemoData.populate(russianContainer.mainContext, language: .ru)
        #expect(russian.all.filter { $0 !== russian.trip }.allSatisfy { $0.currencyCode == "USD" })
        #expect(russian.trip.currencyCode == "EUR")
        #expect(russian.trip.name == "Поездка в Лиссабон")
    }

    @Test("Kitchen Renovation: $280 over budget, 29 % bought, 3 must-haves, 4 links with pictures")
    func renovation() throws {
        let pictures = Dictionary(uniqueKeysWithValues: DemoData.Picture.allCases.map { ($0, Data([1])) })
        let lists = try DemoData.populate(container.mainContext, language: .en, pictures: pictures)
        let summary = lists.renovation.summary
        #expect(summary.budget == 4_500)
        #expect(summary.planned == 4_780)
        #expect(summary.isOverBudget)
        #expect(summary.mustHaveCount == 3)
        #expect(summary.mustHavePlanned == 2_470)
        // DD-5: range hood, wall tiles and faucet bought, so the hero tile's bar is not empty.
        #expect(summary.bought == 1_390)
        #expect(summary.boughtFraction > 0.25 && summary.boughtFraction < 0.30)
        let links = lists.renovation.allItems.filter { !$0.urlString.isEmpty }
        #expect(links.count == 4)
        #expect(links.allSatisfy { $0.linkImageData != nil && $0.linkHost != nil })
        #expect(lists.renovation.uuid == DemoData.renovationListID)
        #expect(lists.renovation.sortedGroups.map(\.uuid).contains(DemoData.furnitureGroupID))
    }

    @Test("Gifts and trip: part bought, within budget")
    func progress() throws {
        let lists = try populate(.en)
        let gifts = lists.gifts.summary
        #expect(gifts.planned == 542)
        #expect(gifts.bought == 229)
        #expect(gifts.budgetLeft == 58)
        #expect(!gifts.isOverBudget)
        let trip = lists.trip.summary
        #expect(trip.planned == 1_710)
        #expect(trip.bought == 1_100)
        #expect(!trip.isOverBudget)
    }

    @Test("S5: the daypack has a picture link and a price under 1,000 euros in both languages")
    func screenshotS5Item() throws {
        let pictures = Dictionary(uniqueKeysWithValues: DemoData.Picture.allCases.map { ($0, Data([1])) })
        for language in [DemoData.Language.en, .ru] {
            let lists = try DemoData.populate(container.mainContext, language: language, pictures: pictures)
            let linked = lists.trip.allItems.filter { !$0.urlString.isEmpty }
            #expect(linked.count == 1)
            #expect(linked.first?.linkImageData != nil)
            #expect(linked.first?.price == 65)
            #expect(lists.trip.currencyCode == "EUR")
        }
    }

    @Test("DD-1: evergreen names, no holiday wording", arguments: [DemoData.Language.en, .ru])
    func evergreenNames(language: DemoData.Language) throws {
        let lists = try populate(language)
        #expect(lists.gifts.name == (language == .en ? "Family Gifts" : "Подарки близким"))
        let names = lists.all.flatMap { [$0.name] + $0.sortedGroups.map(\.name) + $0.allItems.map(\.name) }
        let holiday = ["christmas", "new year", "рождеств", "новый год"]
        #expect(!names.contains { name in holiday.contains { name.lowercased().contains($0) } })
    }

    @Test("DD-2…DD-4, S4: \"milk\" finds 3 items to tick and 1 in the archive",
          arguments: [(DemoData.Language.en, "milk"), (.ru, "молок")])
    func milkSearch(language: DemoData.Language, query: String) throws {
        let lists = try populate(language)
        let results = SearchResults(index: SearchIndex(lists: lists.all), query: query)
        #expect(results.sections == [.items, .archive])
        // Rank first (name prefix, then word prefix), then not bought before bought (SR-07).
        let expected = language == .en
            ? ["Milk", "Milk frother", "Oat milk"]
            : ["Молоко", "Вспениватель для молока", "Овсяное молоко"]
        #expect(results.items.map(\.item.name) == expected)
        #expect(results.items.map(\.list.id) == [lists.groceries, lists.moving, lists.groceries].map(\.uuid))
        #expect(results.items.map(\.item.isComplete) == [false, false, true])
        #expect(results.archivedItems.map(\.item.name) == [language == .en ? "Coconut milk" : "Кокосовое молоко"])
        #expect(results.archivedItems.first?.list.id == lists.birthday.uuid)
    }

    @Test("Video B: \"eggs\" and \"sofa\" find one item each, not bought",
          arguments: [(DemoData.Language.en, "eggs", "sofa"), (.ru, "яйц", "диван")])
    func videoSearches(language: DemoData.Language, eggs: String, sofa: String) throws {
        let lists = try populate(language)
        let index = SearchIndex(lists: lists.all)
        let eggResults = SearchResults(index: index, query: eggs)
        #expect(eggResults.sections == [.items])
        #expect(eggResults.items.map(\.item.name) == [language == .en ? "Eggs" : "Яйца"])
        #expect(eggResults.items.first?.item.isComplete == false)
        let sofaResults = SearchResults(index: index, query: sofa)
        #expect(sofaResults.sections == [.items])
        #expect(sofaResults.items.map(\.item.name) == [language == .en ? "Velvet sofa" : "Бархатный диван"])
        #expect(sofaResults.items.first?.list.id == lists.renovation.uuid)
        #expect(sofaResults.items.first?.groupID == DemoData.furnitureGroupID)
    }

    @Test("Video B: \"light\" inside Kitchen Renovation leaves only Lighting with Pendant lights",
          arguments: [(DemoData.Language.en, "light"), (.ru, "свет")])
    func lightFilter(language: DemoData.Language, query: String) throws {
        let lists = try populate(language)
        let lighting = try #require(lists.renovation.sortedGroups.first { $0.sortIndex == 2 })
        let listFilter = try #require(ListFilter(groups: SearchIndex.source(of: lists.renovation).groups,
                                                 query: query))
        #expect(listFilter.groups.map(\.id) == [lighting.uuid])
        #expect(listFilter.groups.first?.itemIDs == lighting.sortedItems.map(\.uuid))
    }

    @Test("DD-6: the on-disk demo data fills an empty store once, never twice")
    func populateIfEmpty() throws {
        let context = container.mainContext
        #expect(try DemoData.populateIfEmpty(context, language: .en))
        #expect(try !DemoData.populateIfEmpty(context, language: .en))
        #expect(try context.fetchCount(FetchDescriptor<ListModel>()) == 7)
    }

    #if DEBUG
    @Test("DD-6: -UITestsDemoDataOnDisk counts only without -UITests")
    func demoDataOnDiskArgument() {
        #expect(LaunchConfiguration.wantsDemoDataOnDisk(arguments: ["app", "-UITestsDemoDataOnDisk"]))
        #expect(!LaunchConfiguration.wantsDemoDataOnDisk(arguments: ["app", "-UITests", "-UITestsDemoDataOnDisk"]))
        #expect(!LaunchConfiguration.wantsDemoDataOnDisk(arguments: ["app", "-UITestsDemoData"]))
    }
    #endif

    @Test("List colours of the screenshots: no red or orange next to statuses (VP-03)")
    func colors() throws {
        let lists = try populate(.en)
        #expect(lists.gifts.color == .green)
        #expect(lists.renovation.color == .blue)
    }

    @Test("Russian amounts are the English ones: same currencies, budgets and totals")
    func russianMatchesEnglish() throws {
        let english = try populate(.en)
        let russianContainer = try Persistence.makeInMemoryContainer()
        let russian = try DemoData.populate(russianContainer.mainContext, language: .ru)
        for (en, ru) in zip(english.all, russian.all) {
            #expect(ru.currencyCode == en.currencyCode, "\(ru.name)")
            #expect(ru.budget == en.budget, "\(ru.name)")
            #expect(ru.summary.planned == en.summary.planned, "\(ru.name)")
            #expect(ru.summary.bought == en.summary.bought, "\(ru.name)")
            #expect(ru.allItems.compactMap(\.price).sorted() == en.allItems.compactMap(\.price).sorted(), "\(ru.name)")
        }
        // The frames' story: $280 over, $58 to spare.
        #expect(russian.renovation.summary.planned == 4_780)
        #expect(russian.renovation.budget == 4_500)
        #expect(russian.gifts.summary.budgetLeft == 58)
        #expect(!russian.all.contains { $0.currencyCode == "RUB" })
    }

    @Test("S3: the shared product costs $189 in the list's dollars, in both languages",
          arguments: [DemoData.Language.en, .ru])
    func shareProduct(language: DemoData.Language) throws {
        let product = DemoProduct.forLanguage(language)
        let renovation = try populate(language).renovation
        #expect(product.price == 189)
        #expect(product.currencyCode == renovation.currencyCode)
    }

    @Test("The launch language picks the set")
    func language() {
        #expect(DemoData.Language.forLaunch(preferredLocalizations: ["ru"]) == .ru)
        #expect(DemoData.Language.forLaunch(preferredLocalizations: ["en"]) == .en)
        #expect(DemoData.Language.forLaunch(preferredLocalizations: []) == .en)
    }
}
