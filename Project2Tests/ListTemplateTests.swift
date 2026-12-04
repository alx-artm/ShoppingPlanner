//
//  ListTemplateTests.swift
//  Project2Tests
//
//  Spec 03 LI-12 / LI-13: five quick-start templates. Each one fills a draft
//  with a name, icon and color, and creates 3–5 empty groups in order.
//  Spec 14 HT-01…HT-08: the seasonal Holiday Gifts template and its window.
//

import Foundation
import SwiftData
import Testing
@testable import Project2

@MainActor
@Suite("ListTemplate", .tags(.listInfo))
struct ListTemplateTests {

    /// What the user sees on a given day is `available(on:calendar:)` (HT-03); `allCases` is
    /// every template, also the ones a deep link opens out of season (HT-05).
    @Test("HT-05 there are six templates: Holiday Gifts first, then the five of LI-12")
    func sixTemplates() {
        #expect(ListTemplate.allCases == [.holidayGifts, .roomRenovation, .moving, .gifts, .trip, .backToSchool])
        #expect(Set(ListTemplate.allCases.map(\.id)).count == 6)
        #expect(ListTemplate.allCases.filter(\.isSeasonal) == [.holidayGifts])
    }

    // MARK: - Season window (HT-03, HT-04)

    /// A fixed Gregorian calendar and time zone: the boundaries must not depend on the
    /// CI machine's zone (spec 14 §10.6).
    nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }()

    nonisolated static func date(_ year: Int, _ month: Int, _ day: Int,
                                 _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day,
                                           hour: hour, minute: minute, second: second))!
    }

    struct Day: CustomTestStringConvertible, Sendable {
        let date: Date
        let inSeason: Bool
        let label: String
        var testDescription: String { label }
    }

    nonisolated static let boundaryDays: [Day] = [
        Day(date: date(2026, 11, 14, 23, 59, 59), inSeason: false, label: "14 Nov 23:59:59"),
        Day(date: date(2026, 11, 15, 0, 0, 0), inSeason: true, label: "15 Nov 00:00"),
        Day(date: date(2026, 12, 31, 23, 59), inSeason: true, label: "31 Dec"),
        Day(date: date(2027, 1, 1, 0, 0), inSeason: true, label: "1 Jan (new year)"),
        Day(date: date(2027, 1, 14, 23, 59, 59), inSeason: true, label: "14 Jan 23:59:59"),
        Day(date: date(2027, 1, 15, 0, 0, 0), inSeason: false, label: "15 Jan 00:00"),
        Day(date: date(2028, 2, 29), inSeason: false, label: "29 Feb (leap year)"),
        Day(date: date(2027, 7, 1), inSeason: false, label: "1 Jul"),
        // HT-04: the window has no year, so it comes back without a release.
        Day(date: date(2027, 11, 15, 0, 0), inSeason: true, label: "15 Nov next year"),
        Day(date: date(2030, 1, 10), inSeason: true, label: "10 Jan 2030"),
    ]

    @Test("HT-03 in season Holiday Gifts is first, otherwise the five of LI-12 in their order",
          arguments: boundaryDays)
    func availableTemplates(_ day: Day) {
        let regular: [ListTemplate] = [.roomRenovation, .moving, .gifts, .trip, .backToSchool]
        let expected = day.inSeason ? [.holidayGifts] + regular : regular
        #expect(ListTemplate.available(on: day.date, calendar: Self.calendar) == expected)
    }

    @Test("HT-03 the calendar's time zone decides the day, not UTC")
    func windowUsesTheCalendarsTimeZone() {
        // 14 Nov 23:30 in Warsaw is still 14 Nov there, but already 15 Nov in Tokyo.
        let lateOn14th = Self.date(2026, 11, 14, 23, 30)
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        #expect(!ListTemplate.available(on: lateOn14th, calendar: Self.calendar).contains(.holidayGifts))
        #expect(ListTemplate.available(on: lateOn14th, calendar: tokyo).first == .holidayGifts)
    }

    @Test("HT-04 the window is one month/day constant: 15 Nov – 14 Jan, no year")
    func windowConstant() {
        #expect(ListTemplate.holidaySeason == SeasonWindow(start: .init(month: 11, day: 15),
                                                           end: .init(month: 1, day: 14)))
    }

    @Test("HT-06 -UITestsToday parses a yyyy-MM-dd day to noon of that day, rejects anything else")
    func uiTestsTodayParsing() {
        let day = LaunchConfiguration.noon(ofDay: "2026-12-15", calendar: Self.calendar)
        #expect(day == Self.date(2026, 12, 15, 12))
        for bad in ["", "2026-12", "2026-13-01", "2027-02-29", "15.12.2026", "2026-12-15-1", "abc"] {
            #expect(LaunchConfiguration.noon(ofDay: bad, calendar: Self.calendar) == nil, "\(bad)")
        }
    }

    // MARK: - Holiday Gifts in Russian (HT-02)

    @Test("HT-02 Holiday Gifts and its groups are translated to Russian",
          arguments: [("Holiday Gifts", "Подарки на Новый год"), ("Mom", "Мама"), ("Dad", "Папа"),
                      ("Kids", "Дети"), ("Friends", "Друзья"), ("Table & Decor", "Стол и декор")])
    func russianCatalog(key: String, ru: String) throws {
        let bundle = try ArchiveTests.languageBundle("ru")
        #expect(bundle.localizedString(forKey: key, value: nil, table: nil) == ru)
    }

    @Test("HT-08 a list made from Holiday Gifts stays an ordinary list after the season")
    func holidayListOutlivesTheSeason() throws {
        let f = try StoreFixture()
        let list = f.store.createList(from: ListDraft(template: .holidayGifts, currencyCode: "USD"))

        // Out of season the picker no longer offers the template…
        #expect(!ListTemplate.available(on: Self.date(2027, 7, 1), calendar: Self.calendar)
            .contains(.holidayGifts))
        // …but nothing about the list depends on the date: it is neither deleted nor archived.
        #expect(try f.count(ListModel.self) == 1)
        #expect(list.isArchived == false)
        #expect(list.sortedGroups.count == ListTemplate.holidayGifts.groupNames.count)
    }

    @Test("LI-12 every template has a name, a catalog symbol and 3–5 distinct groups",
          arguments: ListTemplate.allCases)
    func templateShape(_ template: ListTemplate) {
        #expect(!template.name.isEmpty)
        #expect(IconCatalog.symbols.contains(template.iconName),
                "\(template.iconName) is not offered in List Info, so it wouldn't show as selected")
        #expect((3...5).contains(template.groupNames.count))
        #expect(Set(template.groupNames).count == template.groupNames.count)
        #expect(template.groupNames.allSatisfy { PlannerStore.normalizedName($0) == $0 })
    }

    struct Expected: CustomTestStringConvertible, Sendable {
        let template: ListTemplate
        let name: String
        let icon: String
        let color: FavoriteColor
        let groups: [String]

        var testDescription: String { name }
    }

    nonisolated static let english: [Expected] = [
        Expected(template: .holidayGifts, name: "Holiday Gifts", icon: "snowflake", color: .green,
                 groups: ["Mom", "Dad", "Kids", "Friends", "Table & Decor"]),
        Expected(template: .roomRenovation, name: "Room Renovation", icon: "paintbrush", color: .orange,
                 groups: ["Furniture", "Materials", "Decor", "Lighting"]),
        Expected(template: .moving, name: "Moving", icon: "shippingbox", color: .purple,
                 groups: ["Packing", "Furniture", "Appliances", "Services"]),
        Expected(template: .gifts, name: "Gifts", icon: "gift", color: .red,
                 groups: ["Family", "Friends", "Colleagues"]),
        Expected(template: .trip, name: "Trip", icon: "airplane", color: .mint,
                 groups: ["Tickets", "Accommodation", "Gear", "Food"]),
        Expected(template: .backToSchool, name: "Back to School", icon: "backpack", color: .green,
                 groups: ["Stationery", "Clothes", "Books", "Electronics"]),
    ]

    @Test("LI-12 createList(from: template draft) makes the expected list and empty groups in order",
          .englishUI, arguments: english)
    func createFromTemplate(_ e: Expected) throws {
        let (template, name, icon, color, groups) = (e.template, e.name, e.icon, e.color, e.groups)
        let f = try StoreFixture(currency: "EUR")
        let draft = ListDraft(template: template, currencyCode: "EUR")
        #expect(draft.name == name)
        #expect(draft.canSave)

        let list = f.store.createList(from: draft)

        #expect(list.name == name)
        #expect(list.iconName == icon)
        #expect(list.iconKind == .symbol)
        #expect(list.color == color)
        #expect(list.currencyCode == "EUR", "templates use the main currency (LI-03)")
        #expect(list.budget == nil)
        #expect(list.isPinned == false)
        #expect(list.sortedGroups.map(\.name) == groups)
        #expect(list.allItems.isEmpty, "template groups are empty")
        #expect(try f.count(GroupModel.self) == groups.count)
    }

    @Test("LI-13 after creation template names are plain user strings: they can be renamed",
          arguments: ListTemplate.allCases)
    func editableAfterCreation(_ template: ListTemplate) throws {
        let f = try StoreFixture()
        let list = f.store.createList(from: ListDraft(template: template, currencyCode: "USD"))
        let group = try #require(list.sortedGroups.first)

        f.store.renameList(list, to: "Mine")
        f.store.renameGroup(group, to: "First")

        #expect(list.name == "Mine")
        #expect(list.sortedGroups.first?.name == "First")
    }

    @Test("LI-12 the template's values can be changed in List Info before ✓")
    func draftIsEditable() throws {
        let f = try StoreFixture()
        var draft = ListDraft(template: .trip, currencyCode: "USD")
        draft.name = "Rome"
        draft.color = .blue
        draft.groupNames.removeLast()

        let list = f.store.createList(from: draft)

        #expect(list.name == "Rome")
        #expect(list.color == .blue)
        #expect(list.sortedGroups.count == ListTemplate.trip.groupNames.count - 1)
    }
}
