//
//  DemoDataTests.swift
//  Project2Tests
//
//  Spec 13 §5.4: the App Store screenshot data (`DemoData`, `-UITestsDemoData`). The frames
//  promise what these check: three pinned lists, an over-budget renovation with 3 must-haves,
//  a trip in euros, round roubles in Russian, and an archived list for the Archive row.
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

    @Test("Currencies: local currency, the trip in euros in both languages")
    func currencies() throws {
        let english = try populate(.en)
        #expect(english.all.filter { $0 !== english.trip }.allSatisfy { $0.currencyCode == "USD" })
        #expect(english.trip.currencyCode == "EUR")

        // Its own container, kept alive: a context stops working without it.
        let russianContainer = try Persistence.makeInMemoryContainer()
        let russian = try DemoData.populate(russianContainer.mainContext, language: .ru)
        #expect(russian.all.filter { $0 !== russian.trip }.allSatisfy { $0.currencyCode == "RUB" })
        #expect(russian.trip.currencyCode == "EUR")
        #expect(russian.trip.name == "Поездка в Лиссабон")
    }

    @Test("Kitchen Renovation: $280 over budget, 3 must-haves, 4 links with pictures")
    func renovation() throws {
        let pictures = Dictionary(uniqueKeysWithValues: DemoData.Picture.allCases.map { ($0, Data([1])) })
        let lists = try DemoData.populate(container.mainContext, language: .en, pictures: pictures)
        let summary = lists.renovation.summary
        #expect(summary.budget == 4_500)
        #expect(summary.planned == 4_780)
        #expect(summary.isOverBudget)
        #expect(summary.mustHaveCount == 3)
        #expect(summary.mustHavePlanned == 2_470)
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

    @Test("List colours of the screenshots: no red or orange next to statuses (VP-03)")
    func colors() throws {
        let lists = try populate(.en)
        #expect(lists.gifts.color == .green)
        #expect(lists.renovation.color == .blue)
    }

    @Test("Russian amounts are the English ones × 100: whole roubles")
    func roundRoubles() throws {
        let russian = try populate(.ru)
        #expect(russian.renovation.summary.planned == 478_000)
        #expect(russian.gifts.budget == 60_000)
        let prices = russian.all.filter { $0 !== russian.trip }.flatMap(\.allItems).compactMap(\.price)
        #expect(!prices.isEmpty)
        #expect(prices.allSatisfy { Decimal(NSDecimalNumber(decimal: $0).intValue) == $0 })
    }

    @Test("The launch language picks the set")
    func language() {
        #expect(DemoData.Language.forLaunch(preferredLocalizations: ["ru"]) == .ru)
        #expect(DemoData.Language.forLaunch(preferredLocalizations: ["en"]) == .en)
        #expect(DemoData.Language.forLaunch(preferredLocalizations: []) == .en)
    }
}
