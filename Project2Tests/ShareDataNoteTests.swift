//
//  ShareDataNoteTests.swift
//  Project2Tests
//
//  Spec 14 §4 (release 1.0.1): the composer's hints about page data it couldn't get.
//  SE-56 "Price not found on this page" (Safari) and SE-59 "open this page in Safari" (another
//  app sent only the link). The rule is the pure `ShareDataNote.resolve`; the model tests check
//  what feeds it (the price field, the title lookup, the app's text).
//

import Foundation
import Testing
@testable import Project2

@Suite("Share Extension: data notes", .tags(.shareExtension))
struct ShareDataNoteRuleTests {
    typealias Input = ShareDataNote.Input

    /// Safari, no price on the page, empty field, nothing about the title.
    private static let safariNoPrice = Input(isFromSafari: true, hasPagePrice: false, isPriceEmpty: true,
                                             isTitleLookupFinished: false, hasPageTitle: true, hasAppText: false)
    /// Another app, the lookup ended without a title, no text from the app.
    private static let appNoData = Input(isFromSafari: false, hasPagePrice: false, isPriceEmpty: true,
                                         isTitleLookupFinished: true, hasPageTitle: false, hasAppText: false)

    private static func with(_ input: Input, _ change: (inout Input) -> Void) -> Input {
        var input = input
        change(&input)
        return input
    }

    @Test("SE-56 / SE-59 the table of cases", arguments: [
        // SE-56: Safari
        ("Safari, no page price, empty field", safariNoPrice, ShareDataNote.notFound),
        ("Safari, the user typed a price", with(safariNoPrice) { $0.isPriceEmpty = false }, nil),
        ("Safari, a page price (prefilled, or a hint in another currency)", with(safariNoPrice) { $0.hasPagePrice = true }, nil),
        ("Safari, a page price, the user cleared the field", with(safariNoPrice) { $0.hasPagePrice = true; $0.isPriceEmpty = true }, nil),
        ("Safari without a title is still not 'open in Safari'",
         with(safariNoPrice) { $0.hasPagePrice = true; $0.hasPageTitle = false; $0.isTitleLookupFinished = true }, nil),
        // SE-59: another app
        ("App, lookup ended without a title, no app text", appNoData, .openInSafari),
        ("App, the lookup is still running", with(appNoData) { $0.isTitleLookupFinished = false }, nil),
        ("App, a title came", with(appNoData) { $0.hasPageTitle = true }, nil),
        ("App, the app's text gave a name", with(appNoData) { $0.hasAppText = true }, nil),
        ("App, a typed price doesn't hide it", with(appNoData) { $0.isPriceEmpty = false }, .openInSafari),
        ("App, an app with data is never 'price not found'", with(appNoData) { $0.hasPageTitle = true; $0.isPriceEmpty = true }, nil),
    ] as [(String, Input, ShareDataNote?)])
    func rule(_ name: String, _ input: Input, _ expected: ShareDataNote?) {
        #expect(ShareDataNote.resolve(input) == expected, "\(name)")
    }
}

@MainActor
@Suite("Share Extension: data notes in the composer", .tags(.shareExtension))
final class ShareDataNoteComposerTests {
    private let fixture: StoreFixture
    private let usd: ListModel
    private let eur: ListModel

    /// Home order: "Dollars" (pinned, USD, preselected), then "Euros" (EUR).
    init() throws {
        fixture = try StoreFixture(currency: "USD")
        eur = fixture.store.createList(name: "Euros", currencyCode: "EUR")
        usd = fixture.store.createList(name: "Dollars", isPinned: true, currencyCode: "USD")
    }

    private func model(page: SharePage?, link: String = ShareSafariFixture.link, text: String? = nil,
                       fetcher: (any LinkMetadataFetching)? = nil) throws -> ShareComposerModel {
        try ShareSafariFixture.model(fixture, page: page, link: link, text: text, fetcher: fetcher)
    }

    // MARK: SE-56 Safari

    @Test("SE-56 no price on the page: the note while the field is empty; a digit hides it, clearing shows it again")
    func notFoundFollowsTheField() throws {
        let composer = try model(page: ShareSafariFixture.page())
        #expect(composer.dataNote == .notFound)
        #expect(composer.pagePriceHint == nil)
        #expect(composer.canSave, "the note never blocks Save")

        composer.editPrice("4")
        #expect(composer.dataNote == nil)
        composer.editPrice("")
        #expect(composer.dataNote == .notFound)
        composer.editPrice("   ")
        #expect(composer.dataNote == .notFound, "blank is empty")
        composer.editPrice("abc")
        #expect(composer.hasPriceError)
        #expect(composer.dataNote == nil, "\"Not a price\" shows instead")
    }

    @Test("SE-56 a page price in another currency keeps its own hint (SE-07), never both")
    func pagePriceInAnotherCurrency() throws {
        let composer = try model(page: ShareSafariFixture.page(price: "449.00", currency: "EUR"))
        #expect(composer.selectedList === usd)
        #expect(composer.pagePriceHint != nil)
        #expect(composer.dataNote == nil)
    }

    @Test("SE-56 a prefilled page price, even cleared by the user, is no 'not found'")
    func prefilledThenCleared() throws {
        let composer = try model(page: ShareSafariFixture.page(price: "449.00", currency: "USD"))
        #expect(composer.priceText.isEmpty == false)
        #expect(composer.dataNote == nil)
        composer.editPrice("")
        #expect(composer.dataNote == nil)
    }

    @Test("SE-56 the note is the same in every list and in a new list")
    func notFoundInEveryDestination() throws {
        let composer = try model(page: ShareSafariFixture.page())
        composer.destination = .list(eur.uuid)
        #expect(composer.dataNote == .notFound)
        composer.destination = .newList
        #expect(composer.dataNote == .notFound)
    }

    // MARK: SE-59 another app

    @Test("SE-59 only a link: nothing until the lookup ends; no title → open in Safari; an edited name keeps it")
    func openInSafariAfterLookup() throws {
        let composer = try model(page: nil, link: "https://www.zara.com/pl/en/jacket-p1.html")
        #expect(composer.name == "zara.com")
        #expect(composer.dataNote == nil, "the title may still come")

        composer.titleLookupEnded(with: nil)
        #expect(composer.dataNote == .openInSafari)
        composer.editName("Jacket")
        #expect(composer.dataNote == .openInSafari, "it is about the picture and price, not the name")
        composer.editPrice("199")
        #expect(composer.dataNote == .openInSafari)
        #expect(composer.canSave)
    }

    @Test("SE-59 a title from the lookup, or a name from the app's text: no note", arguments: [
        (nil, "KIVIK sofa - IKEA"),
        ("KIVIK 3-seat sofa", nil),
        ("KIVIK 3-seat sofa", "   "),
    ] as [(String?, String?)])
    func noNoteWithData(_ appText: String?, _ title: String?) throws {
        let composer = try model(page: nil, text: appText)
        composer.titleLookupEnded(with: title)
        #expect(composer.dataNote == nil)
    }

    @Test("SE-59 a title that cleans to nothing counts as no title")
    func blankTitleIsNoTitle() throws {
        let composer = try model(page: nil)
        composer.titleLookupEnded(with: "   ")
        #expect(composer.pageTitle == nil)
        #expect(composer.dataNote == .openInSafari)
    }

    /// Fails at once, like a shop that refuses non-browser requests.
    private struct FailingFetcher: LinkMetadataFetching {
        func fetch(_ url: URL) async throws -> LinkPreview { throw URLError(.cannotConnectToHost) }
    }

    @Test("SE-59 a failed lookup ends it: the note appears after start()")
    func failedLookup() async throws {
        let composer = try model(page: nil, fetcher: FailingFetcher())
        composer.start()
        for _ in 0..<200 where composer.dataNote == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(composer.isTitleLookupFinished)
        #expect(composer.dataNote == .openInSafari)
    }

    @Test("SE-59 Cancel or Save stops the lookup: it never ends, no note")
    func cancelledLookup() async throws {
        let composer = try model(page: nil, fetcher: FailingFetcher())
        composer.start()
        composer.cancel()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!composer.isTitleLookupFinished)
        #expect(composer.dataNote == nil)
    }
}
