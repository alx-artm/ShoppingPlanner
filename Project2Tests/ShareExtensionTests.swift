//
//  ShareExtensionTests.swift
//  Project2Tests
//
//  Spec 06 Part B (M7, PR 1): the logic of the Share Extension, tested from the app's test
//  target because the files are shared by target membership (B7). Input parsing (SE-01a),
//  name cleaning (SE-02), defaults (SE-03, SE-04), the compose model and saving (SE-05,
//  SE-06, SE-09, SE-09b), the extension's store (SE-11a, SE-12), the app's inbox (SE-10b)
//  and the main-currency mirror (SE-18). Nothing here touches CloudKit or the real App Group.
//

import Foundation
import SwiftData
import Testing
@testable import Project2

extension Tag {
    /// Share Extension (spec 06 Part B, SE-xx).
    @Tag static var shareExtension: Self
}

// MARK: - Input and name

@Suite("Share Extension: input and name", .tags(.shareExtension))
struct SharePayloadTests {
    private func payload(_ urls: [String], _ texts: [String] = []) -> SharePayload? {
        guard case .link(let payload) = ShareInput.from(urls: urls.compactMap(URL.init(string:)), texts: texts) else {
            return nil
        }
        return payload
    }

    @Test("SE-01a (b) only public.url: the link, normalized, without a text")
    func urlOnly() throws {
        let shared = try #require(payload(["https://www.IKEA.com/us/en/p/kivik?color=blue"]))
        #expect(shared.urlString == "https://www.IKEA.com/us/en/p/kivik?color=blue")
        #expect(shared.appText == nil)
        #expect(shared.host == "ikea.com")
    }

    @Test("SE-01a (c) public.url + public.plain-text: the text is a name candidate")
    func urlAndText() throws {
        let shared = try #require(payload(["https://shop.example.com/a"], ["  KIVIK 3-seat sofa \n"]))
        #expect(shared.appText == "KIVIK 3-seat sofa")
    }

    @Test("SE-01a (c) a text that is a link, contains the link, is blank or longer than 150 is no name")
    func textIgnored() throws {
        let url = "https://shop.example.com/a"
        #expect(try #require(payload([url], [url])).appText == nil)
        #expect(try #require(payload([url], ["Look: \(url)"])).appText == nil)
        #expect(try #require(payload([url], ["   "])).appText == nil)
        #expect(try #require(payload([url], [String(repeating: "a", count: 151)])).appText == nil)
        #expect(try #require(payload([url], [String(repeating: "a", count: 150)])).appText?.count == 150)
    }

    @Test("SE-01a (d) mailto:, file:// and a host without a dot are unsupported",
          arguments: ["mailto:shop@example.com", "file:///tmp/a.html", "https://localhost/a", "ftp://example.com/a"])
    func unsupported(_ link: String) {
        #expect(ShareInput.from(urls: [URL(string: link)!], texts: []) == .unsupported)
    }

    @Test("SE-01a nothing at all is unsupported, a text without a link is \"No link found\" (SE-34); a file URL before a web link is skipped")
    func noLinkAndMixed() throws {
        #expect(ShareInput.from(urls: [], texts: []) == .unsupported)
        #expect(ShareInput.from(urls: [], texts: ["  "]) == .unsupported)
        #expect(ShareInput.from(urls: [], texts: ["milk"]) == .noLink)
        let shared = try #require(payload(["file:///tmp/a.html", "https://example.com/b"]))
        #expect(shared.urlString == "https://example.com/b")
    }

    // MARK: Text from shop apps (spec 06 Part C, SE-31, SE-32)

    @Test("SE-31 the first http(s) link written in the text; SE-32 the rest is the name candidate", arguments: [
        // Share strings as shop apps write them (sanitized).
        ("Смотри, что я нашёл в ZARA: https://www.zara.com/by/ru/kurtka-p08372233.html?v1=613288606",
         "https://www.zara.com/by/ru/kurtka-p08372233.html?v1=613288606", "Смотри, что я нашёл в ZARA"),
        ("KIVIK 3-seat sofa – IKEA https://www.ikea.com/pl/pl/p/kivik-sofa-s39405/",
         "https://www.ikea.com/pl/pl/p/kivik-sofa-s39405/", "KIVIK 3-seat sofa – IKEA"),
        ("Check out this deal on Amazon: Echo Dot https://a.co/d/abc123X",
         "https://a.co/d/abc123X", "Check out this deal on Amazon: Echo Dot"),
        ("Sprawdź tę ofertę na Allegro: Słuchawki WENOM https://allegro.pl/oferta/sluchawki-wenom-17191731000",
         "https://allegro.pl/oferta/sluchawki-wenom-17191731000", "Sprawdź tę ofertę na Allegro: Słuchawki WENOM"),
        ("https://www.zara.com/pl/pl/sukienka-p08609956.html", "https://www.zara.com/pl/pl/sukienka-p08609956.html", nil),
        ("https://a.example.com/x https://b.example.com/y", "https://a.example.com/x", nil),
        ("Lamp (https://shop.example.com/lamp).", "https://shop.example.com/lamp", "Lamp"),
        ("Lamp: https://shop.example.com/lamp, 49 zł", "https://shop.example.com/lamp", "Lamp: , 49 zł"),
        ("Wiki https://en.wikipedia.org/wiki/Chair_(furniture)", "https://en.wikipedia.org/wiki/Chair_(furniture)", "Wiki"),
        ("HTTPS://SHOP.EXAMPLE.COM/A — Sofa", "HTTPS://SHOP.EXAMPLE.COM/A", "Sofa"),
    ] as [(String, String, String?)])
    func linkInText(_ text: String, _ link: String, _ name: String?) throws {
        let shared = try #require(payload([], [text]))
        #expect(shared.urlString == ItemLink.normalized(link))
        #expect(shared.appText == name)
    }

    @Test("SE-31 no web link written with its scheme: mailto, ftp, a bare domain → \"No link found\"",
          arguments: ["mailto:a@b.com", "ftp://x.com/y", "zara.com/abc", "Write to shop@example.com", "Milk, bread"])
    func noLinkInText(_ text: String) {
        #expect(ShareInput.from(urls: [], texts: [text]) == .noLink)
    }

    @Test("SE-31 a public.url wins over a link in the text (SE-09); a non-web URL is still unsupported")
    func urlWinsOverText() throws {
        let shared = try #require(payload(["https://shop.example.com/a"], ["Other https://other.example.com/b"]))
        #expect(shared.urlString == "https://shop.example.com/a")
        #expect(ShareInput.from(urls: [URL(string: "mailto:a@b.com")!], texts: ["https://shop.example.com/a"]) == .unsupported)
    }

    @Test("SE-32 the name candidate: no more than 150 characters, else none; the next text may give one")
    func textNameLimits() throws {
        let long = String(repeating: "a", count: 151)
        #expect(try #require(payload([], ["\(long) https://shop.example.com/a"])).appText == nil)
        #expect(try #require(payload([], ["https://shop.example.com/a", "KIVIK sofa"])).appText == "KIVIK sofa")
    }

    @Test("SE-32 the composer cleans the text name like a title: the site name goes, the host is the fallback")
    @MainActor
    func textNameInComposer() throws {
        let fixture = try StoreFixture()
        guard case .link(let shared) = ShareInput.from(
            urls: [], texts: ["KIVIK 3-seat sofa – IKEA https://www.ikea.com/pl/pl/p/kivik-sofa-s39405/"]) else {
            Issue.record("no link"); return
        }
        let composer = ShareComposerModel(payload: shared, store: fixture.store,
                                          shareDefaults: ShareDefaults(defaults: try #require(UserDefaults(suiteName: "SE-32"))),
                                          mainCurrencyCode: "USD", titleFetcher: nil)
        #expect(composer.name == "KIVIK 3-seat sofa")
        #expect(composer.payload.urlString == "https://www.ikea.com/pl/pl/p/kivik-sofa-s39405/")
    }

    @Test("SE-02 ShareTitle.clean", arguments: [
        ("KIVIK 3-seat sofa - IKEA", "ikea.com", "KIVIK 3-seat sofa"),
        ("Amazon.com: Apple AirPods Pro", "amazon.com", "Apple AirPods Pro"),
        ("Sofa | Shop", "ikea.com", "Sofa | Shop"),
        ("  Lamp\n\n  with   shade  ", "example.com", "Lamp with shade"),
        ("Диван угловой — Hoff", "hoff.ru", "Диван угловой"),
        ("Кресло | OZON", "ozon.ru", "Кресло"),
        ("Kettle - Argos", "argos.co.uk", "Kettle"),
        ("IKEA", "ikea.com", "IKEA"),
        ("iPhone 17 Pro - Apple", "apple.com", "iPhone 17 Pro"),
        ("Handmade mug · Etsy", "etsy.com", "Handmade mug"),
    ])
    func cleanTitle(_ raw: String, _ host: String, _ expected: String) {
        #expect(ShareTitle.clean(raw, host: host) == expected)
    }

    @Test("SE-02 an empty title gives nil (the caller uses the host); at most 150 characters")
    func cleanLimits() {
        #expect(ShareTitle.clean("  \n ", host: "ikea.com") == nil)
        #expect(ShareTitle.clean(nil, host: "ikea.com") == nil)
        #expect(ShareTitle.clean(String(repeating: "x", count: 400), host: "ikea.com")?.count == 150)
    }
}

// MARK: - Defaults

@Suite("Share Extension: defaults", .tags(.shareExtension))
final class ShareDefaultsTests {
    private let suiteName = "ShareDefaultsTests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private let a = UUID(), b = UUID(), c = UUID()

    @Test("SE-03 the last list if it is still active, else the first in Home order, else nil")
    func listRule() {
        let lists: [ShareDefaults.ListCandidate] = [.init(id: a), .init(id: b)]
        #expect(ShareDefaults.listID(last: b, lists: lists) == b)
        #expect(ShareDefaults.listID(last: c, lists: lists) == a) // archived or deleted
        #expect(ShareDefaults.listID(last: nil, lists: lists) == a)
        #expect(ShareDefaults.listID(last: a, lists: []) == nil)
    }

    @Test("SE-04 the last group of the list, else the ⌘N rule with every group expanded, else nil")
    func groupRule() {
        let date = Date(timeIntervalSince1970: 1000)
        let groups: [NewItemTarget.Candidate] = [
            .init(id: a, isExpanded: true, lastItemAddedAt: date),
            .init(id: b, isExpanded: true, lastItemAddedAt: date.addingTimeInterval(60)),
        ]
        #expect(ShareDefaults.groupID(last: a, groups: groups) == a)
        #expect(ShareDefaults.groupID(last: c, groups: groups) == b) // newest item
        #expect(ShareDefaults.groupID(last: nil, groups: []) == nil)
    }

    @Test("SE-03 keys share.lastListID and share.lastGroupID.<listID>")
    func keys() {
        let store = ShareDefaults(defaults: defaults)
        store.recordSave(listID: a, groupID: b)
        #expect(defaults.string(forKey: "share.lastListID") == a.uuidString)
        #expect(defaults.string(forKey: "share.lastGroupID.\(a.uuidString)") == b.uuidString)
        #expect(store.lastListID == a)
        #expect(store.lastGroupID(in: a) == b)
        #expect(store.lastGroupID(in: c) == nil)
    }

    @Test("SE-18 the extension reads the main currency from the group, else the region default")
    func mainCurrency() {
        #expect(SharedDefaults.mainCurrencyCode(in: defaults, locale: Locale(identifier: "de_DE")) == "EUR")
        defaults.set("JPY", forKey: SharedDefaults.mainCurrencyKey)
        #expect(SharedDefaults.mainCurrencyCode(in: defaults, locale: Locale(identifier: "de_DE")) == "JPY")
    }

    @Test("SE-18 AppSettings mirrors the main currency at launch and on every change")
    @MainActor
    func appSettingsMirror() throws {
        let appSuite = "ShareDefaultsTests.app.\(UUID().uuidString)"
        let appDefaults = try #require(UserDefaults(suiteName: appSuite))
        defer { UserDefaults().removePersistentDomain(forName: appSuite) }
        let settings = AppSettings(defaults: appDefaults, sharedDefaults: defaults, locale: Locale(identifier: "ru_RU"))
        #expect(defaults.string(forKey: "mainCurrencyCode") == "RUB")
        settings.mainCurrencyCode = "GBP"
        #expect(defaults.string(forKey: "mainCurrencyCode") == "GBP")
    }
}

// MARK: - Compose and save

@MainActor
@Suite("Share Extension: compose and save", .tags(.shareExtension))
final class ShareComposerTests {
    private let suiteName = "ShareComposerTests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let fixture: StoreFixture

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        fixture = try StoreFixture(currency: "USD")
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private var shareDefaults: ShareDefaults { ShareDefaults(defaults: defaults) }

    // The app's strings in the language the test host runs in (see `UILanguage`).
    private let items = String(localized: "Items", comment: "Name of the group created for the first item of a list without groups.")
    private let newList = PlannerStore.defaultListName

    private func model(_ link: String = "https://www.ikea.com/p/kivik", text: String? = nil,
                       mainCurrency: String = "EUR", locale: String = "en_US",
                       fetcher: (any LinkMetadataFetching)? = nil,
                       titleTimeout: Duration = .seconds(5)) throws -> ShareComposerModel {
        guard case .link(let payload) = ShareInput.from(urls: [try #require(URL(string: link))],
                                                        texts: text.map { [$0] } ?? []) else {
            throw CancellationError()
        }
        return ShareComposerModel(payload: payload, store: fixture.store, shareDefaults: shareDefaults,
                                  mainCurrencyCode: mainCurrency, titleFetcher: fetcher,
                                  titleTimeout: titleTimeout, locale: Locale(identifier: locale))
    }

    /// Home order: "Pinned" (pinned), then "Second", "First" (a new list goes first in All Lists).
    private func makeLists() -> (pinned: ListModel, second: ListModel, first: ListModel) {
        let first = fixture.store.createList(name: "First")
        let second = fixture.store.createList(name: "Second", currencyCode: "JPY")
        let pinned = fixture.store.createList(name: "Pinned", isPinned: true, currencyCode: "EUR")
        return (pinned, second, first)
    }

    @Test("SE-04a active lists in Home order, archived ones left out; default = first pinned (SE-03)")
    func listsAndDefault() throws {
        let lists = makeLists()
        fixture.store.archiveList(lists.first)
        let composer = try model()
        #expect(composer.lists.map(\.name) == ["Pinned", "Second"])
        #expect(composer.destination == .list(lists.pinned.uuid))
        #expect(composer.currencyCode == "EUR")
    }

    @Test("SE-03 the last list saved to is preselected next time; an archived one is not")
    func lastList() throws {
        let lists = makeLists()
        let group = fixture.store.createGroup(name: "G", in: lists.second)
        shareDefaults.recordSave(listID: lists.second.uuid, groupID: group.uuid)
        #expect(try model().destination == .list(lists.second.uuid))
        fixture.store.archiveList(lists.second)
        #expect(try model().destination == .list(lists.pinned.uuid))
    }

    @Test("SE-04 group default: last used → newest item → first; changing the list resets it")
    func groups() throws {
        let lists = makeLists()
        let a = fixture.store.createGroup(name: "A", in: lists.pinned)
        let b = fixture.store.createGroup(name: "B", in: lists.pinned)
        fixture.clock.advance(by: 60)
        fixture.addItem("x", to: b)
        let composer = try model()
        #expect(composer.groups.map(\.name) == ["A", "B"])
        #expect(composer.groupID == b.uuid)

        shareDefaults.recordSave(listID: lists.pinned.uuid, groupID: a.uuid)
        let again = try model()
        #expect(again.groupID == a.uuid)
        again.destination = .list(lists.second.uuid) // no groups
        #expect(again.groups.isEmpty)
        #expect(again.groupID == nil)
        #expect(again.currencyCode == "JPY")
        again.destination = .list(lists.pinned.uuid)
        #expect(again.groupID == a.uuid)
    }

    @Test("SE-09 Save writes exactly one item at the end of the group with the shared link")
    func save() throws {
        let lists = makeLists()
        let group = fixture.store.createGroup(name: "Living room", in: lists.pinned)
        fixture.addItem("Old", to: group)
        let before = try fixture.count(ItemModel.self)

        let composer = try model("https://www.ikea.com/p/kivik?color=blue")
        composer.titleArrived("KIVIK 3-seat sofa - IKEA")
        composer.editName("  Sofa for the living room ")
        composer.editPrice("449.004")
        composer.isMustHave = true
        let item = try #require(composer.save())

        #expect(try fixture.count(ItemModel.self) == before + 1)
        #expect(item.group === group)
        #expect(group.sortedItems.last === item)
        #expect(item.name == "Sofa for the living room")
        #expect(item.quantity == 1)
        #expect(item.price == Decimal(string: "449"))
        #expect(item.isMustHave)
        #expect(!item.isComplete)
        #expect(item.notes.isEmpty)
        #expect(item.urlString == "https://www.ikea.com/p/kivik?color=blue")
        #expect(item.linkHost == "ikea.com")
        #expect(item.linkTitle == "KIVIK 3-seat sofa") // the page's, not the edited name
        #expect(item.linkImageData == nil)
        #expect(item.linkFetchedAt == nil) // the app loads the picture (LP-01b)
        #expect(shareDefaults.lastListID == lists.pinned.uuid)
        #expect(shareDefaults.lastGroupID(in: lists.pinned.uuid) == group.uuid)
    }

    @Test("SE-09 a list without groups gets the group \"Items\"; no price stays nil, ★ off by default")
    func saveWithoutGroups() throws {
        let lists = makeLists()
        let composer = try model()
        composer.destination = .list(lists.first.uuid)
        #expect(!composer.isMustHave)
        let item = try #require(composer.save())
        #expect(item.group?.name == items)
        #expect(item.group?.list === lists.first)
        #expect(item.price == nil)
        #expect(!item.isMustHave)
        #expect(item.name == "ikea.com") // no title, no text: the host (SE-02)
    }

    @Test("SE-05 no active list: a new list in the main currency with \"Items\" and the item")
    func newListWhenEmpty() throws {
        let composer = try model(text: "Lamp - IKEA", mainCurrency: "GBP")
        #expect(composer.lists.isEmpty)
        #expect(composer.destination == .newList)
        #expect(composer.newListName.isEmpty, "BUG-39: no prefill, the placeholder says \"New List\"")
        #expect(composer.currencyCode == "GBP")
        #expect(composer.name == "Lamp")
        #expect(composer.pageTitle == "Lamp") // also the card and `linkTitle`
        composer.editPrice("12.5")
        let item = try #require(composer.save())
        let list = try #require(item.parentList)
        #expect(try fixture.count(ListModel.self) == 1)
        #expect(list.name == newList, "BUG-36: a blank name saves as \"New List\"")
        #expect(list.currencyCode == "GBP")
        #expect(list.groups?.map(\.name) == [items])
        #expect(item.price == Decimal(string: "12.5"))
    }

    @Test("SE-05, BUG-36 a blank new list name becomes \"New List\" and doesn't block Save")
    func blankNewListName() throws {
        let composer = try model()
        composer.newListName = "   "
        #expect(composer.canSave)
        #expect(try #require(composer.save()).parentList?.name == newList)
    }

    @Test("\"New List…\" with existing lists creates a new list instead")
    func newListChosen() throws {
        _ = makeLists()
        let composer = try model()
        composer.destination = .newList
        composer.newListName = "Gifts"
        #expect(composer.groups.isEmpty)
        let item = try #require(composer.save())
        #expect(item.parentList?.name == "Gifts")
        #expect(try fixture.count(ListModel.self) == 4)
    }

    @Test("SE-06 price: empty → nil, invalid → error and no Save, rounded to the list currency")
    func price() throws {
        let lists = makeLists()
        let composer = try model(locale: "ru_RU")
        #expect(!composer.hasPriceError)
        composer.editPrice("abc")
        #expect(composer.hasPriceError)
        #expect(!composer.canSave)
        #expect(composer.save() == nil)
        composer.editPrice("-5")
        #expect(composer.hasPriceError)
        composer.editPrice("1299,5")
        #expect(composer.parsedPrice == .amount(Decimal(string: "1299.5")!))
        composer.destination = .list(lists.second.uuid) // JPY: no fraction digits
        #expect(composer.parsedPrice == .amount(Decimal(1300)))
        composer.editPrice("")
        #expect(composer.parsedPrice == .empty)
        #expect(composer.canSave)
    }

    @Test("SE-09a Save is off for a blank name")
    func blankName() throws {
        let composer = try model()
        composer.editName("   ")
        #expect(!composer.canSave)
        #expect(composer.save() == nil)
        #expect(try fixture.count(ItemModel.self) == 0)
    }

    @Test("SE-02a a late title replaces the prefilled name, never the user's own")
    func lateTitle() throws {
        let composer = try model(text: "From the app")
        #expect(composer.name == "From the app")
        composer.titleArrived("Page title - IKEA")
        #expect(composer.name == "Page title")
        composer.editName("Mine")
        composer.titleArrived("Other title")
        #expect(composer.name == "Mine")
        #expect(composer.pageTitle == "Other title")
    }

    /// Answers with `title` after `delay`; a cancelled wait throws at once.
    private struct DelayedFetcher: LinkMetadataFetching {
        let delay: Duration
        let title: String

        func fetch(_ url: URL) async throws -> LinkPreview {
            try await Task.sleep(for: delay)
            return LinkPreview(title: title, imageData: nil)
        }
    }

    @Test("B2 the page title from the fetcher replaces the prefilled host")
    func fetchedTitle() async throws {
        let composer = try model(fetcher: DelayedFetcher(delay: .milliseconds(10), title: "KIVIK sofa - IKEA"))
        composer.start()
        for _ in 0..<200 where composer.pageTitle == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(composer.name == "KIVIK sofa")
    }

    @Test("B.4 p.5 a title slower than the timeout is dropped; the name stays the host")
    func titleTimeout() async throws {
        let composer = try model(fetcher: DelayedFetcher(delay: .seconds(30), title: "Late"),
                                 titleTimeout: .milliseconds(50))
        composer.start()
        try await Task.sleep(for: .milliseconds(500))
        #expect(composer.pageTitle == nil)
        #expect(composer.name == "ikea.com")
    }

    @Test("SE-09b not saving (Cancel) writes nothing and keeps the last list")
    func cancel() throws {
        let lists = makeLists()
        let group = fixture.store.createGroup(name: "G", in: lists.second)
        shareDefaults.recordSave(listID: lists.second.uuid, groupID: group.uuid)
        let lists0 = try fixture.count(ListModel.self), items0 = try fixture.count(ItemModel.self)
        let composer = try model()
        composer.destination = .list(lists.pinned.uuid)
        composer.cancel()
        #expect(try fixture.count(ListModel.self) == lists0)
        #expect(try fixture.count(ItemModel.self) == items0)
        #expect(shareDefaults.lastListID == lists.second.uuid)
    }

    // MARK: New group (spec 14 §1.5)

    @Test("SE-50/SE-52 a named group is created on Save, last in the list, with the item; the next default")
    func newGroupInList() throws {
        let lists = makeLists()
        fixture.store.createGroup(name: "A", in: lists.pinned)
        fixture.store.createGroup(name: "B", in: lists.pinned)
        let composer = try model()
        #expect(composer.groupID != nil)
        #expect(composer.newGroupPrefill == "") // the picker's alert starts empty, like the app's
        let groups0 = try fixture.count(GroupModel.self)

        composer.nameNewGroup("  Bath   room ")
        #expect(composer.groupID == nil)
        #expect(composer.pendingGroupName == "Bath room")
        #expect(composer.groupToCreate == "Bath room")
        #expect(composer.newGroupPrefill == "Bath room")
        #expect(try fixture.count(GroupModel.self) == groups0) // nothing before Save

        let item = try #require(composer.save())
        let group = try #require(item.group)
        #expect(try fixture.count(GroupModel.self) == groups0 + 1)
        #expect(group.name == "Bath room")
        #expect(group.list === lists.pinned)
        #expect(lists.pinned.sortedGroups.map(\.name) == ["A", "B", "Bath room"])
        #expect(shareDefaults.lastListID == lists.pinned.uuid)
        #expect(shareDefaults.lastGroupID(in: lists.pinned.uuid) == group.uuid)
        #expect(try model().groupID == group.uuid)
    }

    @Test("SE-52 D2 = A: a name a group of the list already has picks that group, no duplicate",
          arguments: ["Living room", "living ROOM", "  Living   room "])
    func newGroupNameExists(_ typed: String) throws {
        let lists = makeLists()
        fixture.store.createGroup(name: "Kitchen", in: lists.pinned)
        let living = fixture.store.createGroup(name: "Living room", in: lists.pinned)
        let composer = try model()
        let groups0 = try fixture.count(GroupModel.self)

        composer.nameNewGroup(typed)
        #expect(composer.groupID == living.uuid) // picked at once: no "(new)" in the row
        #expect(composer.pendingGroupName == nil)
        #expect(composer.groupToCreate == nil)
        #expect(try #require(composer.save()).group === living)
        #expect(try fixture.count(GroupModel.self) == groups0)
    }

    @Test("SE-52 D2 = A also at Save: the new list's group a failed Save made is matched by name")
    func newGroupMatchedAtSave() throws {
        let lists = makeLists()
        let composer = try model()
        composer.destination = .list(lists.first.uuid) // no groups
        composer.nameNewGroup("Gifts")
        let first = composer.resolveDestination()
        composer.nameNewGroup("GIFTS")
        let retry = composer.resolveDestination()
        #expect(retry.group === first.group)
        #expect(lists.first.groups?.count == 1)
        #expect(first.group.name == "Gifts")
    }

    @Test("SE-50 a blank name changes nothing; picking a group drops the named one")
    func newGroupBlankAndPick() throws {
        let lists = makeLists()
        let a = fixture.store.createGroup(name: "A", in: lists.pinned)
        let composer = try model()
        composer.nameNewGroup(" \n ")
        #expect(composer.groupID == a.uuid)
        #expect(composer.pendingGroupName == nil)

        composer.nameNewGroup("New")
        #expect(composer.pendingGroupName == "New")
        composer.groupID = a.uuid // the picker
        #expect(composer.pendingGroupName == nil)
        #expect(composer.groupToCreate == nil)
    }

    @Test("SE-51 a list without groups and a new list: \"Items\" until named, the alert starts with it")
    func newGroupWithoutGroups() throws {
        let composer = try model(text: "Lamp - IKEA")
        #expect(composer.destination == .newList)
        #expect(composer.groupToCreate == items)
        #expect(composer.newGroupPrefill == items)
        composer.nameNewGroup("Bathroom")
        #expect(composer.groupToCreate == "Bathroom")
        #expect(composer.newGroupPrefill == "Bathroom")

        let item = try #require(composer.save())
        let list = try #require(item.parentList)
        #expect(try fixture.count(ListModel.self) == 1)
        #expect(list.groups?.map(\.name) == ["Bathroom"])
        #expect(item.group?.name == "Bathroom")
        #expect(shareDefaults.lastGroupID(in: list.uuid) == item.group?.uuid)
    }

    @Test("SE-53 changing the list drops the named group: the other list gets its own default")
    func newGroupResetOnListChange() throws {
        let lists = makeLists()
        let a = fixture.store.createGroup(name: "A", in: lists.pinned)
        let composer = try model()
        composer.nameNewGroup("Bathroom")
        composer.destination = .list(lists.second.uuid) // no groups
        #expect(composer.pendingGroupName == nil)
        #expect(composer.groupToCreate == items)
        composer.destination = .newList
        #expect(composer.groupToCreate == items)
        composer.nameNewGroup("Gifts")
        composer.destination = .list(lists.pinned.uuid)
        #expect(composer.pendingGroupName == nil)
        #expect(composer.groupID == a.uuid)
        #expect(try #require(composer.save()).group === a)
    }

    @Test("SE-53 a retry after a failed Save reuses the list and group it created, with the latest names")
    func newGroupRetry() throws {
        _ = makeLists()
        let composer = try model()
        composer.destination = .newList
        composer.newListName = "Bath"
        composer.nameNewGroup("Tiles")
        let lists0 = try fixture.count(ListModel.self), groups0 = try fixture.count(GroupModel.self)

        let first = composer.resolveDestination() // the item write then failed
        composer.newListName = "Bathroom"
        composer.nameNewGroup("Tiles and grout")
        let retry = composer.resolveDestination()

        #expect(retry.list === first.list)
        #expect(retry.group === first.group)
        #expect(try fixture.count(ListModel.self) == lists0 + 1)
        #expect(try fixture.count(GroupModel.self) == groups0 + 1)
        #expect(retry.list.name == "Bathroom")
        #expect(retry.group.name == "Tiles and grout")
    }

    // MARK: New list with List Info (spec 14 SE-41…SE-48)

    @Test("SE-42, BUG-39 the new list's draft: LI-03 defaults in the main currency, an empty name, no template groups")
    func newListDraftDefaults() throws {
        let composer = try model(mainCurrency: "PLN")
        #expect(composer.newListDraft == ListDraft(currencyCode: "PLN"))
        #expect(composer.newListDraft.color == .blue)
        #expect(composer.newListDraft.iconName == "cart")
        #expect(composer.newListDraft.iconKind == .symbol)
        #expect(composer.newListDraft.budget == nil)
        #expect(!composer.newListDraft.isPinned)
        #expect(composer.newListDraft.groupNames.isEmpty)
        #expect(composer.newListName.isEmpty)
        composer.newListDraft.name = "Gifts"
        #expect(composer.newListName == "Gifts", "the inline field and the form share the name")
    }

    @Test("BUG-39 ✓ in the form \"New List…\" opens: the draft becomes the new list and the destination")
    func chooseNewListFromAList() throws {
        let lists = makeLists()
        let composer = try model(mainCurrency: "USD")
        #expect(composer.destination == .list(lists.pinned.uuid))
        var draft = composer.newListDraft
        draft.name = "Bathroom"
        draft.currencyCode = "PLN"
        draft.color = .mint
        draft.budget = 800
        draft.isPinned = true
        composer.chooseNewList(draft)

        #expect(composer.destination == .newList)
        #expect(composer.newListDraft == draft)
        #expect(composer.newListName == "Bathroom")
        #expect(composer.currencyCode == "PLN") // SE-45
        #expect(composer.groups.isEmpty)
        #expect(composer.groupToCreate == items)
        let list = try #require(composer.save()?.parentList)
        #expect(list.name == "Bathroom")
        #expect(list.currencyCode == "PLN")
        #expect(list.color == .mint)
        #expect(list.budget == 800)
        #expect(list.isPinned)
    }

    @Test("BUG-39 ✓ again in New List mode replaces the draft; without ✓ the list picked before stays")
    func chooseNewListAgain() throws {
        let lists = makeLists()
        let composer = try model()
        // ✕ calls nothing: the destination and the draft are as they were.
        #expect(composer.destination == .list(lists.pinned.uuid))
        #expect(composer.newListName.isEmpty)

        var draft = composer.newListDraft
        draft.name = "Bath"
        composer.chooseNewList(draft)
        draft.name = "Bathroom"
        draft.currencyCode = "JPY"
        composer.chooseNewList(draft)
        #expect(composer.destination == .newList)
        #expect(composer.newListName == "Bathroom")
        #expect(composer.currencyCode == "JPY")
    }

    @Test("SE-45 New List mode: the price field follows the draft's currency; a list's own currency otherwise")
    func newListCurrency() throws {
        let lists = makeLists()
        let composer = try model(mainCurrency: "USD")
        #expect(composer.currencyCode == "EUR") // Pinned
        composer.newListDraft.currencyCode = "PLN"
        #expect(composer.currencyCode == "EUR", "the draft doesn't touch an existing list's price field")

        composer.destination = .newList
        #expect(composer.currencyCode == "PLN")
        composer.editPrice("1299.5")
        #expect(composer.parsedPrice == .amount(Decimal(string: "1299.5")!))
        composer.newListDraft.currencyCode = "JPY" // no fraction digits
        #expect(composer.currencyCode == "JPY")
        #expect(composer.parsedPrice == .amount(Decimal(1300)))
        #expect(composer.priceText == "1299.5", "a typed price is kept, only read in the new currency")
        #expect(composer.duplicateGroupName == nil)

        composer.destination = .list(lists.second.uuid)
        #expect(composer.currencyCode == "JPY") // Second's own
    }

    @Test("SE-46 Save creates exactly one list with every attribute of the draft, one group, one item")
    func newListWithAttributes() throws {
        let lists = makeLists()
        let composer = try model(mainCurrency: "USD")
        composer.destination = .newList
        var draft = composer.newListDraft
        draft.name = "  Bathroom renovation "
        draft.iconName = "🛁"
        draft.iconKind = .emoji
        draft.color = .mint
        draft.budget = Decimal(8000)
        draft.currencyCode = "PLN"
        draft.isPinned = true
        composer.newListDraft = draft // the form's ✓
        composer.editPrice("249.99")
        let lists0 = try fixture.count(ListModel.self)
        let groups0 = try fixture.count(GroupModel.self)
        let items0 = try fixture.count(ItemModel.self)

        let item = try #require(composer.save())
        let list = try #require(item.parentList)
        #expect(try fixture.count(ListModel.self) == lists0 + 1)
        #expect(try fixture.count(GroupModel.self) == groups0 + 1)
        #expect(try fixture.count(ItemModel.self) == items0 + 1)
        #expect(list.name == "Bathroom renovation")
        #expect(list.iconName == "🛁")
        #expect(list.iconKind == .emoji)
        #expect(list.color == .mint)
        #expect(list.budget == Decimal(8000))
        #expect(list.currencyCode == "PLN")
        #expect(list.isPinned)
        #expect(list.groups?.map(\.name) == [items])
        #expect(item.price == Decimal(string: "249.99"))
        // `newListSortIndex(pinned:)`: a pinned list goes last in Pinned.
        #expect(fixture.store.lists(pinned: true).map(\.name) == ["Pinned", "Bathroom renovation"])
        #expect(list.sortIndex > lists.pinned.sortIndex)
        #expect(shareDefaults.lastListID == list.uuid)
        #expect(shareDefaults.lastGroupID(in: list.uuid) == item.group?.uuid)
    }

    @Test("SE-46 pinned → last in Pinned, unpinned → first in All Lists; no budget stays nil",
          arguments: [false, true])
    func newListPinPlacement(pinned: Bool) throws {
        _ = makeLists()
        let composer = try model()
        composer.destination = .newList
        composer.newListDraft.isPinned = pinned
        let list = try #require(composer.save()?.parentList)
        #expect(list.isPinned == pinned)
        #expect(list.budget == nil)
        let section = fixture.store.lists(pinned: pinned)
        #expect((pinned ? section.last : section.first) === list)
    }

    @Test("SE-47 a retry after a failed Save gives the list it created the draft's latest values")
    func newListRetryUpdatesAttributes() throws {
        _ = makeLists()
        let composer = try model(mainCurrency: "USD")
        composer.destination = .newList
        composer.newListDraft.budget = Decimal(100)
        let lists0 = try fixture.count(ListModel.self)
        let groups0 = try fixture.count(GroupModel.self)
        let first = composer.resolveDestination() // the item write then failed

        var draft = composer.newListDraft
        draft.name = "Kitchen"
        draft.color = .orange
        draft.iconName = "fork.knife"
        draft.currencyCode = "EUR"
        draft.budget = nil
        draft.isPinned = true
        composer.newListDraft = draft
        let retry = composer.resolveDestination()

        #expect(retry.list === first.list)
        #expect(retry.group === first.group)
        #expect(try fixture.count(ListModel.self) == lists0 + 1)
        #expect(try fixture.count(GroupModel.self) == groups0 + 1)
        #expect(retry.list.name == "Kitchen")
        #expect(retry.list.color == .orange)
        #expect(retry.list.iconName == "fork.knife")
        #expect(retry.list.currencyCode == "EUR")
        #expect(retry.list.budget == nil)
        #expect(retry.list.isPinned)
    }

    @Test("SE-48 the draft outlives a detour to another list; nothing is written before Save")
    func newListDraftKept() throws {
        let lists = makeLists()
        let lists0 = try fixture.count(ListModel.self)
        let groups0 = try fixture.count(GroupModel.self)
        let composer = try model()
        composer.destination = .newList
        var draft = composer.newListDraft
        draft.name = "Gifts"
        draft.color = .magenta
        draft.currencyCode = "GBP"
        draft.budget = Decimal(50)
        composer.newListDraft = draft

        composer.destination = .list(lists.second.uuid)
        composer.destination = .newList
        #expect(composer.newListDraft == draft)
        #expect(composer.currencyCode == "GBP")

        composer.cancel() // SE-09b: Cancel writes nothing, the list included
        #expect(try fixture.count(ListModel.self) == lists0)
        #expect(try fixture.count(GroupModel.self) == groups0)
    }
}

@Suite("Share Extension: List Info row value (SE-41, SE-55)", .tags(.shareExtension))
struct ShareListInfoSummaryTests {
    private static func draft(_ name: String, _ currency: String, budget: String? = nil) -> ListDraft {
        var draft = ListDraft(currencyCode: currency)
        draft.name = name
        draft.budget = budget.flatMap { Decimal(string: $0) }
        return draft
    }

    @Test("budgetText: the budget in the draft's currency and the given locale; none without a budget",
          arguments: [
              (draft("A", "PLN", budget: "8000"), "en_US", "PLN 8,000"),
              (draft("A", "USD", budget: "8000"), "en_US", "$8,000"),
              (draft("A", "EUR", budget: "12.5"), "en_US", "€12.50"),
              (draft("A", "JPY", budget: "1500"), "en_US", "¥1,500"),
              (draft("A", "RUB", budget: "8000"), "ru_RU", "8 000 ₽"),
              (draft("A", "EUR", budget: "0"), "en_US", "€0"),
              (draft("A", "EUR"), "en_US", nil),
          ] as [(ListDraft, String, String?)])
    func budgetText(_ draft: ListDraft, _ locale: String, _ expected: String?) {
        let text = ShareComposerModel.budgetText(of: draft, locale: Locale(identifier: locale))
        #expect(text?.plainSpaces == expected)
    }

    @Test("listInfoSummary: name, currency code, and the budget when there is one", .englishUI, arguments: [
        (draft("Gifts", "USD"), "Gifts, USD"),
        (draft(" Bath room ", "PLN", budget: "8000"), "Bath room, PLN, budget PLN 8,000"),
        (draft("Trip", "EUR", budget: "0"), "Trip, EUR, budget €0"),
        (draft("   ", "GBP"), "New List, GBP"),
    ] as [(ListDraft, String)])
    func summary(_ draft: ListDraft, _ expected: String) {
        let text = ShareComposerModel.listInfoSummary(of: draft, locale: Locale(identifier: "en_US"))
        #expect(text.plainSpaces == expected)
    }
}

@Suite("Share Extension: new group name (SE-52, D2 = A)", .tags(.shareExtension))
struct ShareGroupNameTests {
    @Test("normalized: trimmed, inner runs of whitespace made one space, blank is nil", arguments: [
        ("Bathroom", "Bathroom"),
        ("  Bathroom  ", "Bathroom"),
        ("Bath   room", "Bath room"),
        ("Bath\t\nroom", "Bath room"),
        ("Ванная  комната ", "Ванная комната"),
        ("", nil),
        ("   ", nil),
        (" \n\t ", nil),
    ] as [(String, String?)])
    func normalized(_ raw: String, _ expected: String?) {
        #expect(ShareGroupName.normalized(raw) == expected)
    }

    @Test("isSame: equal once normalized, ignoring case; a blank name matches nothing", arguments: [
        ("Living room", "Living room", true),
        ("Living room", "living ROOM", true),
        (" Living  room ", "Living room", true),
        ("ВАННАЯ", "ванная", true),
        ("Living room", "Livingroom", false),
        ("Living room", "Living room 2", false),
        ("", "", false),
        ("  ", "", false),
    ])
    func isSame(_ lhs: String, _ rhs: String, _ expected: Bool) {
        #expect(ShareGroupName.isSame(lhs, rhs) == expected)
        #expect(ShareGroupName.isSame(rhs, lhs) == expected)
    }

    @Test("match: the first group in display order with the name, else nil")
    func match() {
        let groups = ["Kitchen", "Bath", "bath"]
        #expect(ShareGroupName.match("BATH", in: groups, name: { $0 }) == "Bath")
        #expect(ShareGroupName.match("Hall", in: groups, name: { $0 }) == nil)
        #expect(ShareGroupName.match("Kitchen", in: [String](), name: { $0 }) == nil)
    }
}

// MARK: - Extension store and the app's inbox

@MainActor
@Suite("Share Extension: shared store and inbox", .tags(.shareExtension, .iCloudSync))
final class ShareStoreTests {
    private let root = URL.temporaryDirectory.appending(path: "ShareStoreTests-\(UUID().uuidString)",
                                                       directoryHint: .isDirectory)
    private let suiteName = "ShareStoreTests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test("SE-11a the extension uses the group's store, never CloudKit; no App Group → unavailable")
    func extensionLocation() throws {
        let group = root.appending(path: "Group", directoryHint: .isDirectory)
        let location = try #require(StoreLocation.forShareExtension(appGroupContainer: group))
        let app = StoreLocation.resolve(appGroupContainer: group, applicationSupport: root, isCloudKitEnabled: true)
        #expect(location.storeURL == app.storeURL)
        #expect(!location.usesCloudKit)
        #expect(app.usesCloudKit)
        #expect(StoreLocation.forShareExtension(appGroupContainer: nil) == nil)
    }

    /// The extension's stack: its own container on the file, author "shareExtension".
    private func extensionStore(at location: StoreLocation) throws -> (ModelContainer, PlannerStore) {
        let container = try Persistence.makeContainer(at: location)
        container.mainContext.author = ShareInbox.author
        return (container, PlannerStore(context: container.mainContext, defaultCurrencyCode: "EUR"))
    }

    @Test("SE-12 the extension creates the store file; then the app opens it with the same schema")
    func extensionCreatesStore() throws {
        let location = try #require(StoreLocation.forShareExtension(appGroupContainer: root))
        #expect(!FileManager.default.fileExists(atPath: location.storeURL.path))
        do {
            // The container must outlive its context (`_` would release it at once).
            let (container, store) = try extensionStore(at: location)
            withExtendedLifetime(container) {
                let list = store.createList(name: "Wishlist")
                let group = store.createGroup(name: "Items", in: list)
                #expect(store.addSharedItem(name: "Lamp", to: group, price: 10, urlString: "https://example.com/lamp",
                                            pageTitle: nil, isMustHave: false) != nil)
            }
        }
        #expect(FileManager.default.fileExists(atPath: location.storeURL.path))
        // The app's container (`.none` here: tests never use CloudKit).
        let app = try Persistence.makeContainer(at: location)
        let items = try app.mainContext.fetch(FetchDescriptor<ItemModel>())
        #expect(items.map(\.name) == ["Lamp"])
    }

    @Test("SE-10 a group already loaded in the app shows the extension's item after pull")
    func loadedRelationshipIsUpdated() throws {
        let location = try #require(StoreLocation.forShareExtension(appGroupContainer: root))
        let app = try Persistence.makeContainer(at: location)
        let appStore = PlannerStore(context: app.mainContext, defaultCurrencyCode: "EUR")
        let appList = appStore.createList(name: "Mine")
        let appGroup = appStore.createGroup(name: "G", in: appList)
        appStore.addItem(name: "App item", to: appGroup)
        #expect(appGroup.items?.count == 1) // loaded, as on the list screen

        let (extensionContainer, store) = try extensionStore(at: location)
        let group = try #require(try extensionContainer.mainContext.fetch(FetchDescriptor<GroupModel>()).first)
        #expect(store.addSharedItem(name: "Shared", to: group, price: nil, urlString: "https://example.com/a",
                                    pageTitle: nil, isMustHave: false) != nil)

        let ids = ShareInbox(context: app.mainContext, defaults: defaults).pull()
        #expect(ids.count == 1)
        #expect(appGroup.items?.map(\.name).sorted() == ["App item", "Shared"])
        #expect(appList.allItems.count == 2)
    }

    @Test("SE-10 a list already loaded in the app shows the group the extension created")
    func loadedListGetsNewGroup() throws {
        let location = try #require(StoreLocation.forShareExtension(appGroupContainer: root))
        let app = try Persistence.makeContainer(at: location)
        let appStore = PlannerStore(context: app.mainContext, defaultCurrencyCode: "EUR")
        let appList = appStore.createList(name: "Empty")
        #expect(appList.groups?.isEmpty == true)

        let (extensionContainer, store) = try extensionStore(at: location)
        let list = try #require(try extensionContainer.mainContext.fetch(FetchDescriptor<ListModel>()).first)
        let group = store.createGroup(name: "Items", in: list)
        #expect(store.addSharedItem(name: "Shared", to: group, price: nil, urlString: "https://example.com/a",
                                    pageTitle: nil, isMustHave: false) != nil)

        #expect(ShareInbox(context: app.mainContext, defaults: defaults).pull().count == 1)
        #expect(appList.sortedGroups.map(\.name) == ["Items"])
        #expect(appList.allItems.map(\.name) == ["Shared"])
    }

    @Test("SE-10b the inbox returns the extension's new items once and ignores the app's own")
    func inbox() throws {
        let location = try #require(StoreLocation.forShareExtension(appGroupContainer: root))
        let app = try Persistence.makeContainer(at: location)
        let appStore = PlannerStore(context: app.mainContext, defaultCurrencyCode: "EUR")
        let appList = appStore.createList(name: "Mine")
        let appGroup = appStore.createGroup(name: "G", in: appList)
        appStore.addItem(name: "App item", to: appGroup)

        let inbox = ShareInbox(context: app.mainContext, defaults: defaults)
        #expect(inbox.pull().isEmpty) // only the app's transactions so far

        let (extensionContainer, store) = try extensionStore(at: location)
        let list = try #require(try extensionContainer.mainContext.fetch(FetchDescriptor<ListModel>()).first)
        let group = try #require(list.groups?.first)
        let shared = try #require(store.addSharedItem(name: "Shared", to: group, price: nil,
                                                       urlString: "https://example.com/a", pageTitle: nil,
                                                       isMustHave: false))
        let sharedID = shared.uuid

        #expect(inbox.pull() == [sharedID])
        #expect(inbox.pull().isEmpty) // the token moved on
        // The app's context sees the item without a new container.
        let names = try app.mainContext.fetch(FetchDescriptor<ItemModel>()).map(\.name).sorted()
        #expect(names == ["App item", "Shared"])

        appStore.addItem(name: "Another app item", to: appGroup)
        #expect(inbox.pull().isEmpty)
        // A new inbox with the same defaults continues from the saved token.
        #expect(ShareInbox(context: app.mainContext, defaults: defaults).pull().isEmpty)
    }
}
