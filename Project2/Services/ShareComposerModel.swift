//
//  ShareComposerModel.swift
//  Project2
//
//  The state and rules of the Share Extension's compose screen (spec 06 B.2, SE-02...SE-09).
//  Independent of `NSExtensionContext`: in go a `SharePayload` and a `PlannerStore`, out comes
//  a saved item. The same screen runs in the app for UI tests (`-UITestsShareComposer`, B.5).
//
//  Memory (B.4 p.7): it fetches the active lists and the groups of the selected list only.
//  Items are never loaded, except the newest `createdAt` per group for the ⌘N rule and the
//  items with the shared link for the duplicate hint (SE-15).
//
//  From Safari (PR 2) the page data prefills the name (og:title, title), the picture
//  (og:image, `ShareImageLoading`) and the price (`SharePrice`, B1).
//
//  Release 1.0.1 (spec 14 §4): `dataNote` says when the page data didn't come — no price on a
//  Safari page (SE-56), or another app sent only the link (SE-59); the rule is `ShareDataNote`.
//
//  Release 1.0.1 (spec 14 §1.5): a new group, named in the composer and created on Save
//  (`pendingGroupName`, SE-50…SE-53). A name that a group of the list already has picks that
//  group (owner decision D2 = A); the rule is `ShareGroupName`.
//
//  Release 1.0.1 (spec 14 §1.4): the new list is a whole `ListDraft` (`newListDraft`) — name,
//  icon, color, currency, budget, pin — edited in the app's List Info form (`ListInfoForm`)
//  and written only on Save (SE-41…SE-48).
//

import CoreGraphics
import Foundation
import OSLog
import SwiftData

@MainActor
@Observable
final class ShareComposerModel {
    /// Where the item goes.
    enum Destination: Hashable {
        case list(UUID)
        /// "New List…", or no active list at all (SE-05).
        case newList
    }

    let payload: SharePayload
    /// Active lists in Home order (SE-04a). Empty → only "New list" mode.
    private(set) var lists: [ListModel] = []
    /// Groups of the selected list in display order; empty in "New list" mode.
    private(set) var groups: [GroupModel] = []

    var destination: Destination {
        didSet {
            guard destination != oldValue else { return }
            loadGroups() // SE-04: a new list starts from its own default group
            applyPriceSuggestion() // SE-07: the rule depends on the list currency
            findDuplicate() // SE-15
        }
    }
    /// The picked group of the selected list. `nil`: Save creates `groupToCreate` (LD-05a, SE-52).
    var groupID: UUID? {
        didSet {
            // Picking an existing group drops a named new one (SE-50).
            if groupID != nil { pendingGroupName = nil }
        }
    }
    /// A group the user named (SE-50, SE-51), created on Save; normalized, never blank.
    /// Reset when the list changes (SE-53).
    private(set) var pendingGroupName: String?
    /// The list "New List" mode creates on Save (SE-42): List Info's defaults (LI-03) in the main
    /// currency, an empty name (BUG-39: no "Wishlist" prefill; blank saves as "New List", BUG-36),
    /// no template groups. Kept for the whole session, so
    /// picking another list and coming back finds it as it was (SE-48). Nothing is written
    /// before Save.
    var newListDraft: ListDraft {
        didSet {
            // SE-45: the price field follows the new list's currency while it is the destination.
            guard newListDraft.currencyCode != oldValue.currencyCode, selectedList == nil else { return }
            applyPriceSuggestion()
        }
    }

    /// The new list's name, the inline field (SE-05) and the form's name field in one value;
    /// blank becomes "New List" on Save (BUG-36).
    var newListName: String {
        get { newListDraft.name }
        set { newListDraft.name = newValue }
    }

    /// The item name: prefilled (SE-02), then the user's.
    private(set) var name: String
    /// The user typed in the name: a late title no longer replaces it (SE-02a).
    private(set) var isNameEdited = false
    /// The page title for the card and `linkTitle`; `nil` until known.
    private(set) var pageTitle: String?
    /// The title lookup (B2) has ended: an answer, an error or the timeout (SE-59).
    private(set) var isTitleLookupFinished = false

    /// The price as typed, parsed in the list currency (SE-06); prefilled from the page (SE-07).
    private(set) var priceText = ""
    /// The user typed in the price field: the page price no longer changes it (SE-07).
    private(set) var isPriceEdited = false
    /// The one price the page states (Safari only), or `nil`.
    let pagePrice: PagePrice?
    var isMustHave = false

    /// The page picture, shrunk for `linkImageData` (≤ 800 px, ≤ 200 KB); `nil` until loaded.
    private(set) var imageData: Data?
    /// The same picture decoded at the card's size.
    private(set) var cardImage: CGImage?
    /// The group of the selected list that already has an item with this link (SE-15).
    private(set) var duplicateGroupName: String?
    /// A failed save, shown under the form. The extension stays open.
    private(set) var saveError: String?

    @ObservationIgnored private let store: PlannerStore
    @ObservationIgnored private let shareDefaults: ShareDefaults
    @ObservationIgnored private let titleFetcher: (any LinkMetadataFetching)?
    @ObservationIgnored private let imageLoader: (any ShareImageLoading)?
    @ObservationIgnored private var imageTask: Task<Void, Never>?
    /// A list and group a failed Save already created: a retry reuses them, so it doesn't
    /// add a second new list (PR 1 review note).
    @ObservationIgnored private var unsavedList: ListModel?
    @ObservationIgnored private var unsavedGroup: GroupModel?
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var titleTask: Task<Void, Never>?
    @ObservationIgnored private var fetchTask: Task<LinkPreview?, Never>?
    @ObservationIgnored private let titleTimeout: Duration

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Project2", category: "ShareComposer")

    /// - Parameters:
    ///   - mainCurrencyCode: the currency a list created here starts in (SE-18, SE-42).
    ///   - titleFetcher: loads the page title when the payload has none (B2); `nil` = never.
    ///   - titleTimeout: how long the title may take (B.4 p.5: 5 s); later answers are dropped.
    ///   - imageLoader: loads Safari's og:image (B3); `nil` = never.
    init(payload: SharePayload, store: PlannerStore, shareDefaults: ShareDefaults, mainCurrencyCode: String,
         titleFetcher: (any LinkMetadataFetching)?, titleTimeout: Duration = .seconds(5),
         imageLoader: (any ShareImageLoading)? = nil, locale: Locale = .current) {
        self.payload = payload
        self.store = store
        self.shareDefaults = shareDefaults
        self.titleFetcher = titleFetcher
        self.titleTimeout = titleTimeout
        self.imageLoader = imageLoader
        self.locale = locale
        newListDraft = ListDraft(currencyCode: mainCurrencyCode)
        // SE-02: og:title → document.title (Safari) → [LinkPresentation, later] → the app's
        // text (Safari also puts the title into the item) → host.
        let title = payload.page?.cleanedTitle(host: payload.host)
            ?? ShareTitle.clean(payload.appText, host: payload.host)
        name = title ?? payload.host
        pagePrice = payload.page.flatMap(SharePrice.pagePrice(of:))

        let active = store.lists(pinned: true) + store.lists(pinned: false)
        let listID = ShareDefaults.listID(last: shareDefaults.lastListID, lists: active.map { .init(id: $0.uuid) })
        destination = listID.map(Destination.list) ?? .newList
        lists = active
        pageTitle = title
        loadGroups()
        applyPriceSuggestion()
        findDuplicate()
    }

    // MARK: Derived state

    var selectedList: ListModel? {
        guard case .list(let id) = destination else { return nil }
        return lists.first { $0.uuid == id }
    }

    /// The currency of the price field: the selected list's, or the new list's (SE-45).
    var currencyCode: String {
        selectedList?.currencyCode ?? newListDraft.currencyCode
    }

    /// The List Info row's value for VoiceOver (SE-55): "Gifts, PLN, budget PLN 8,000".
    var newListInfoSummary: String {
        Self.listInfoSummary(of: newListDraft, locale: locale)
    }

    /// "<name>, <currency code>[, budget <amount>]"; a blank name reads "New List", as Save
    /// would name it. Static and pure, so the cases are a table test.
    nonisolated static func listInfoSummary(of draft: ListDraft, locale: Locale) -> String {
        let name = PlannerStore.normalizedName(draft.name) ?? PlannerStore.defaultListName
        let base = "\(name), \(draft.currencyCode)"
        guard let amount = budgetText(of: draft, locale: locale) else { return base }
        // The Home row's "budget %@" (`ListStatusText`): already translated, no new catalog key.
        return base + ", " + String(localized: "budget \(amount)")
    }

    /// The draft's budget in its currency ("PLN 8,000"), or `nil` without one.
    nonisolated static func budgetText(of draft: ListDraft, locale: Locale) -> String? {
        draft.budget.map { MoneyFormat.string($0, currencyCode: draft.currencyCode, locale: locale) }
    }

    var parsedPrice: MoneyInput.Parsed {
        MoneyInput.parse(priceText, currencyCode: currencyCode, locale: locale)
    }

    /// "Not a price" under the field (SE-06).
    var hasPriceError: Bool { parsedPrice == .invalid }

    /// Save is off only for a blank name or an invalid price (SE-09a).
    var canSave: Bool {
        PlannerStore.normalizedName(name) != nil && !hasPriceError
    }

    var selectedGroup: GroupModel? {
        groups.first { $0.uuid == groupID }
    }

    /// The name of the group Save will create, for "<name> (new)"; `nil` when an existing
    /// group is picked. Without a picked or named group it is "Items" (LD-05a).
    var groupToCreate: String? {
        if selectedGroup != nil { return nil }
        return pendingGroupName ?? Self.defaultGroupName
    }

    /// What the New Group alert starts with: the named group, else "Items" when the list has no
    /// group to pick (SE-51), else empty like the app's alert (LD-01).
    var newGroupPrefill: String {
        pendingGroupName ?? (groups.isEmpty ? Self.defaultGroupName : "")
    }

    /// The group created for an item when the user didn't name one (LD-05a).
    static var defaultGroupName: String {
        String(localized: "Items", comment: "Name of the group created for the first item of a list without groups.")
    }

    /// What the page price means for the selected list (SE-07).
    var priceSuggestion: SharePrice.Suggestion {
        SharePrice.suggestion(for: pagePrice, listCurrency: currencyCode)
    }

    /// "Page price: $499.00" under an empty field when the page's currency is another one (SE-07).
    var pagePriceHint: String? {
        guard case .hint(let price) = priceSuggestion else { return nil }
        let amount = MoneyFormat.string(price.amount, currencyCode: price.currencyCode, locale: locale)
        return String(localized: "Page price: \(amount)",
                      comment: "Share Extension: under the price field when the page's price is in another currency.")
    }

    /// The hint about missing page data (spec 14 §4, SE-56, SE-59); `nil` = none.
    var dataNote: ShareDataNote? {
        ShareDataNote.resolve(.init(
            isFromSafari: payload.page != nil,
            hasPagePrice: pagePrice != nil,
            isPriceEmpty: parsedPrice == .empty,
            isTitleLookupFinished: isTitleLookupFinished,
            hasPageTitle: pageTitle != nil,
            hasAppText: ShareTitle.clean(payload.appText, host: payload.host) != nil))
    }

    // MARK: Input

    /// The user's own text in the name field (SE-02a).
    func editName(_ text: String) {
        name = text
        isNameEdited = true
    }

    /// The user's own text in the price field (SE-07).
    func editPrice(_ text: String) {
        priceText = text
        isPriceEdited = true
    }

    /// The user named a new group in the alert (SE-50, SE-51). A group of the selected list with
    /// the same name is picked instead, so Save adds no duplicate (D2 = A). A blank name changes
    /// nothing (the alert's Add is off for it anyway).
    func nameNewGroup(_ raw: String) {
        guard let name = ShareGroupName.normalized(raw) else { return }
        if let existing = ShareGroupName.match(name, in: groups, name: \.name) {
            groupID = existing.uuid
        } else {
            groupID = nil
            pendingGroupName = name
        }
    }

    /// ✓ in the List Info form that "New List…" opens (BUG-39): the edited draft becomes the new
    /// list and the destination. ✕ calls nothing, so the list picked before stays.
    func chooseNewList(_ draft: ListDraft) {
        newListDraft = draft
        destination = .newList
    }

    /// Starts what loads after the first frame: the page title (B2) and the picture (B3).
    func start() {
        startTitle()
        startImage()
    }

    /// Loads the page title (B2) when Safari gave none: replaces the prefilled name unless the
    /// user edited it. Given up after `titleTimeout` (LinkPresentation's own timeout was not
    /// honoured in the extension: a heavy page kept loading for 10+ s) and on Save or Cancel.
    private func startTitle() {
        guard titleTask == nil, let titleFetcher,
              payload.page?.cleanedTitle(host: payload.host) == nil else { return }
        let url = payload.url
        let fetch = Task { try? await titleFetcher.fetch(url) }
        fetchTask = fetch
        let timeout = titleTimeout
        titleTask = Task { [weak self] in
            let deadline = Task {
                try? await Task.sleep(for: timeout)
                fetch.cancel()
            }
            let preview = await fetch.value
            deadline.cancel()
            guard !Task.isCancelled, let self else { return }
            self.titleLookupEnded(with: preview?.title)
        }
    }

    /// Loads Safari's og:image (B3). Only Safari has one; from other apps the app loads the
    /// picture later (B2, LP-01b). The loader keeps to 10 MB and 3 s itself (SE-13).
    private func startImage() {
        guard imageTask == nil, let imageLoader, let url = payload.page?.imageURL else { return }
        imageTask = Task { [weak self] in
            let data = await imageLoader.thumbnail(for: url)
            guard !Task.isCancelled, let self else { return }
            self.imageArrived(data)
        }
    }

    /// The card's picture side in pixels: 64 pt at 3×.
    static let cardImagePixelSize = 192

    /// A picture came in (the loader, or tests): kept for Save and decoded at the card's size.
    func imageArrived(_ data: Data?) {
        guard let data else { return }
        imageData = data
        cardImage = LinkThumbnail.displayImage(from: data, maxPixelSize: Self.cardImagePixelSize)
    }

    /// A title came in (the fetch, or tests).
    func titleArrived(_ raw: String?) {
        guard let title = ShareTitle.clean(raw, host: payload.host) else { return }
        pageTitle = title
        if !isNameEdited { name = title }
    }

    /// The title lookup ended (the fetch, or tests): with a title, or `nil` after an error or
    /// the timeout. Only now can the composer say that the app gave no data (SE-59).
    func titleLookupEnded(with raw: String?) {
        titleArrived(raw)
        isTitleLookupFinished = true
    }

    /// Stops the title fetch: the extension is closing.
    func cancel() {
        fetchTask?.cancel()
        titleTask?.cancel()
        imageTask?.cancel()
        fetchTask = nil
        titleTask = nil
        imageTask = nil
    }

    // MARK: Save

    /// Writes exactly one item (SE-09) and remembers the list and group (SE-03).
    /// `nil` when nothing could be saved (`saveError` says why).
    @discardableResult
    func save() -> ItemModel? {
        guard canSave else { return nil }
        cancel()
        let price: Decimal? = if case .amount(let amount) = parsedPrice { amount } else { nil }

        let (list, group) = resolveDestination()
        // The picture only if it is already here (SE-09): Save never waits for it.
        guard let item = store.addSharedItem(name: name, to: group, price: price, urlString: payload.urlString,
                                             pageTitle: pageTitle, isMustHave: isMustHave,
                                             imageData: imageData) else {
            saveError = store.lastErrorMessage ?? String(localized: "Couldn't save your changes. Please try again.")
            Self.logger.error("The shared item was not saved")
            return nil
        }
        shareDefaults.recordSave(listID: list.uuid, groupID: group.uuid)
        return item
    }

    // MARK: Helpers

    /// The list and group Save writes to, created when needed. A list or group a failed Save
    /// created is reused (and the list given the draft's latest values), never created twice (SE-47).
    func resolveDestination() -> (list: ListModel, group: GroupModel) {
        let list: ListModel
        if let selectedList {
            list = selectedList
        } else if let unsavedList {
            store.updateList(unsavedList, with: newListDraft)
            list = unsavedList
        } else {
            // SE-46: every attribute of the draft; `groupNames` is empty (no templates here).
            list = store.createList(from: newListDraft)
            unsavedList = list
        }
        let group: GroupModel
        if let selectedGroup {
            group = selectedGroup
        } else {
            let wanted = groupToCreate ?? Self.defaultGroupName
            if let existing = ShareGroupName.match(wanted, in: list.sortedGroups, name: \.name) {
                // D2 = A: a group with this name is reused, never duplicated (SE-52). This also
                // finds the group a failed Save created under the same name (SE-53).
                group = existing
            } else if let unsavedGroup, unsavedGroup.list?.uuid == list.uuid {
                // A retry after the user renamed the new group: the same group, the new name.
                store.renameGroup(unsavedGroup, to: wanted)
                group = unsavedGroup
            } else {
                group = store.createGroup(name: wanted, in: list)
                unsavedGroup = group
            }
        }
        return (list, group)
    }

    /// Prefills the price from the page while the user hasn't typed (SE-07): the amount when the
    /// currencies match, otherwise an empty field (the hint shows the page price).
    private func applyPriceSuggestion() {
        guard !isPriceEdited else { return }
        if case .prefill(let amount) = priceSuggestion {
            priceText = MoneyInput.editingText(for: amount, currencyCode: currencyCode, locale: locale)
        } else {
            priceText = ""
        }
    }

    /// At most this many items with the same scheme + host + path are compared (SE-15).
    static let duplicateFetchLimit = 200

    /// SE-15: an item of the selected list that links to the same product as the shared link or
    /// the page's canonical URL (owner decisions (b), (d), (d) amended 2026-12-02):
    /// `ItemLink.isSameProduct` — equal once tracking parameters are removed on both sides, or the
    /// product's base page and one of its variants. Items of a new list can't match.
    ///
    /// Stored links keep their tracking parameters, so an `IN` on raw strings can't find them.
    /// Every link of the same product starts with the same scheme + host + path (without a
    /// trailing "/"), so the fetch is a `starts(with:)` (SQL LIKE prefix) on `urlString` only (no
    /// relationships), at most `duplicateFetchLimit` items; their pictures stay on disk
    /// (`.externalStorage`). Links and the list are compared in memory: a predicate through
    /// `group?.list?.uuid` (two optional relationships) threw an Objective-C exception in Core Data.
    private func findDuplicate() {
        guard let list = selectedList else {
            duplicateGroupName = nil
            return
        }
        let listID = list.uuid
        let candidates = payload.duplicateCandidates
        // One or two prefixes (shared, canonical); the second repeats the first when there is one.
        let prefixes = candidates.map(ItemLink.comparisonPrefix)
        let first = prefixes[0]
        let second = prefixes.count > 1 ? prefixes[1] : first
        var descriptor = FetchDescriptor<ItemModel>(
            predicate: #Predicate { $0.urlString.starts(with: first) || $0.urlString.starts(with: second) })
        descriptor.fetchLimit = Self.duplicateFetchLimit
        let matches = (try? store.context.fetch(descriptor)) ?? []
        duplicateGroupName = matches.lazy
            .filter { item in candidates.contains { ItemLink.isSameProduct($0, item.urlString) } }
            .compactMap(\.group)
            .first { $0.list?.uuid == listID }?.name
    }

    private func loadGroups() {
        // SE-53: a named group belongs to the list it was named in.
        pendingGroupName = nil
        guard let list = selectedList else {
            groups = []
            groupID = nil
            return
        }
        groups = list.sortedGroups
        let candidates = groups.map {
            NewItemTarget.Candidate(id: $0.uuid, isExpanded: true, lastItemAddedAt: newestItemDate(in: $0))
        }
        groupID = ShareDefaults.groupID(last: shareDefaults.lastGroupID(in: list.uuid), groups: candidates)
    }

    /// The `createdAt` of the newest item of the group, without loading the items.
    private func newestItemDate(in group: GroupModel) -> Date? {
        let id = group.uuid
        var descriptor = FetchDescriptor<ItemModel>(
            predicate: #Predicate { $0.group?.uuid == id },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        descriptor.propertiesToFetch = [\.createdAt]
        return (try? store.context.fetch(descriptor))?.first?.createdAt
    }
}

/// The name rules of a group named in the composer (spec 14 SE-52, owner decision D2 = A).
/// Pure, so the table of cases is a unit test.
enum ShareGroupName {
    /// Trimmed, with every run of spaces, tabs or line breaks made one space; `nil` if blank.
    static func normalized(_ raw: String) -> String? {
        let words = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Whether two names name the same group: equal once normalized, ignoring case.
    static func isSame(_ lhs: String, _ rhs: String) -> Bool {
        guard let lhs = normalized(lhs), let rhs = normalized(rhs) else { return false }
        return lhs.compare(rhs, options: .caseInsensitive) == .orderedSame
    }

    /// The first group (in the given order) that has this name, or `nil`.
    static func match<Group>(_ name: String, in groups: [Group], name groupName: (Group) -> String) -> Group? {
        groups.first { isSame(groupName($0), name) }
    }
}

/// A hint about page data the composer couldn't get (spec 14 §4). A pure rule, so the table of
/// cases is a unit test; `ShareComposerModel.dataNote` feeds it.
enum ShareDataNote: Equatable, Sendable {
    /// "Price not found on this page" under Price (SE-56): Safari sent the page, but no price
    /// could be read from it (no JSON-LD and no price meta tags, e.g. Zara `/pl/en/`).
    case notFound
    /// "Open this page in Safari" under the link card (SE-59, owner decision D7 = Z-C): another
    /// app sent only the link, and neither its text nor the title lookup gave a name. The
    /// extension can't open Safari itself (`NSExtensionContext.open` is Today/iMessage only).
    case openInSafari

    struct Input: Equatable, Sendable {
        /// `SharePayload.page != nil`: Safari ran the preprocessing script.
        var isFromSafari: Bool
        /// The page states one price (`SharePrice.pagePrice`), in any currency.
        var hasPagePrice: Bool
        /// The price field is empty (an invalid text is not empty: "Not a price" shows instead).
        var isPriceEmpty: Bool
        /// The title lookup ended: an answer, an error or the timeout.
        var isTitleLookupFinished: Bool
        /// A usable page title is known (from the page or the lookup).
        var hasPageTitle: Bool
        /// The sharing app's text gave a name candidate (SE-32).
        var hasAppText: Bool
    }

    /// At most one note: `notFound` needs Safari, `openInSafari` needs another app.
    /// The user's own name doesn't matter for `openInSafari`: it is about the picture and price.
    static func resolve(_ input: Input) -> ShareDataNote? {
        if input.isFromSafari {
            // A price in another currency keeps its own hint (SE-07), never both.
            return !input.hasPagePrice && input.isPriceEmpty ? .notFound : nil
        }
        let gotNoData = input.isTitleLookupFinished && !input.hasPageTitle && !input.hasAppText
        return gotNoData ? .openInSafari : nil
    }
}
