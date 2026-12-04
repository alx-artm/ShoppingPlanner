//
//  DeepLinkTests.swift
//  Project2Tests
//
//  Spec 14 HT-11, HT-13: parsing `sumwise://template/<rawValue>`, and when a link
//  may open List Info (never over a sheet, a dialog or an open list).
//

import Foundation
import Testing
@testable import Project2

@MainActor
@Suite("DeepLink", .tags(.navigation, .listInfo))
struct DeepLinkTests {

    // MARK: - Parsing (HT-11)

    @Test("HT-11 sumwise://template/<rawValue> opens that template, in or out of season",
          arguments: ListTemplate.allCases)
    func templateLink(_ template: ListTemplate) throws {
        let url = try #require(URL(string: "sumwise://template/\(template.rawValue)"))
        #expect(DeepLink(url: url) == .template(template))
    }

    @Test("HT-11 scheme and host ignore case; a trailing slash is fine",
          arguments: ["SUMWISE://template/holidayGifts", "sumwise://Template/holidayGifts",
                      "sumwise://template/holidayGifts/"])
    func caseOfSchemeAndHost(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(DeepLink(url: url) == .template(.holidayGifts))
    }

    @Test("HT-11 anything else is nil: no alert, the app just comes to the front",
          arguments: [
              "sumwise://template/HolidayGifts",          // the raw value's case matters
              "sumwise://template/christmas",             // unknown template
              "sumwise://template",                       // no template
              "sumwise://template/",                      // no template
              "sumwise://list/holidayGifts",              // another host
              "sumwise://template/holidayGifts/extra",    // extra component
              "sumwise://template/holidayGifts?x=1",      // query
              "sumwise://template/holidayGifts#top",      // fragment
              "sumwise://user@template/holidayGifts",     // user
              "sumwise://template:8080/holidayGifts",     // port
              "https://template/holidayGifts",            // another scheme
              "sumwisex://template/holidayGifts",         // another scheme
              "sumwise:template/holidayGifts",            // no host
          ])
    func invalidLinks(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(DeepLink(url: url) == nil)
    }

    // MARK: - When it opens (HT-12, HT-13)

    @Test("HT-12 on Home with nothing open the link becomes List Info, once")
    func opensOnceFromHome() {
        let navigation = AppNavigation()
        navigation.open(.template(.holidayGifts))

        #expect(navigation.takeTemplateRequest(homeIsBusy: false) == .holidayGifts)
        #expect(navigation.takeTemplateRequest(homeIsBusy: false) == nil, "a second sheet never follows")
        #expect(navigation.requestedTemplate == nil)
    }

    @Test("HT-13 with a sheet or dialog on Home the link is dropped, not shown later")
    func droppedWhileHomeIsBusy() {
        let navigation = AppNavigation()
        navigation.open(.template(.holidayGifts))

        #expect(navigation.takeTemplateRequest(homeIsBusy: true) == nil)
        // The sheet closes later: nothing pops up then.
        #expect(navigation.takeTemplateRequest(homeIsBusy: false) == nil)
    }

    @Test("HT-13 with a list open (inline input, its sheets) the link does nothing")
    func ignoredWhileAListIsOpen() throws {
        let f = try StoreFixture()
        let navigation = AppNavigation()
        let list = f.store.createList(name: "Eva")
        navigation.select(list)

        navigation.open(.template(.holidayGifts))

        #expect(navigation.requestedTemplate == nil)
        #expect(navigation.takeTemplateRequest(homeIsBusy: false) == nil)
        #expect(navigation.isSelected(list), "the open list stays open")
    }
}
