//
//  PlannerStore.swift
//  Project2
//
//  The service layer (spec 01 "Service layer", DM-11...DM-19).
//
//  Views read data with `@Query` / model properties, but every create, delete,
//  move and validated change goes through this store. That keeps business rules
//  (trimming, ranges, sortIndex, completedAt, cascade, error handling) in one
//  testable place instead of spreading them over SwiftUI views.
//
//  Plain text fields of an existing object (name, notes, link) may still be bound
//  directly to the model in edit forms; SwiftData autosaves them. Their final
//  value is normalised by `rename...` when the form is closed.
//

import Foundation
import OSLog
import SwiftData

/// The operations the UI needs. A protocol so tests (and a future v2 storage
/// based on CKSyncEngine / Core Data sharing) can provide another implementation.
@MainActor
protocol PlannerStoring: AnyObject {
    var lastErrorMessage: String? { get }
    func clearError()

    // Lists
    @discardableResult
    func createList(name: String, iconName: String?, iconKind: ListIconKind, color: FavoriteColor,
                    isPinned: Bool, budget: Decimal?, currencyCode: String?) -> ListModel
    @discardableResult func createList(from draft: ListDraft) -> ListModel
    func updateList(_ list: ListModel, with draft: ListDraft)
    func renameList(_ list: ListModel, to name: String)
    func setIcon(_ iconName: String, kind: ListIconKind, for list: ListModel)
    func setColor(_ color: FavoriteColor, for list: ListModel)
    @discardableResult func setBudget(_ budget: Decimal?, for list: ListModel) -> Bool
    @discardableResult func setCurrency(_ currencyCode: String, for list: ListModel) -> Bool
    func togglePin(_ list: ListModel)
    func moveList(in section: [ListModel], fromOffsets source: IndexSet, toOffset destination: Int)
    @discardableResult func duplicateList(_ list: ListModel) -> ListModel
    func archiveList(_ list: ListModel)
    func restoreList(_ list: ListModel)
    func deleteList(_ list: ListModel)

    // Groups
    @discardableResult func createGroup(name: String, in list: ListModel) -> GroupModel
    func renameGroup(_ group: GroupModel, to name: String)
    func moveGroup(in list: ListModel, fromOffsets source: IndexSet, toOffset destination: Int)
    func deleteGroup(_ group: GroupModel)

    // Items
    @discardableResult
    func addItem(name: String, to group: GroupModel, quantity: Int, price: Decimal?,
                 urlString: String, notes: String) -> ItemModel?
    func updateItem(_ item: ItemModel, with draft: ItemDraft)
    func renameItem(_ item: ItemModel, to name: String)
    func setQuantity(_ quantity: Int, for item: ItemModel)
    @discardableResult func setPrice(_ price: Decimal?, for item: ItemModel) -> Bool
    func toggleComplete(_ item: ItemModel)
    func toggleMustHave(_ item: ItemModel)
    func moveItem(_ item: ItemModel, to group: GroupModel)
    func moveItems(in group: GroupModel, fromOffsets source: IndexSet, toOffset destination: Int)
    @discardableResult func duplicateItem(_ item: ItemModel) -> ItemModel?
    func deleteItem(_ item: ItemModel)
    @discardableResult func restoreItem(_ snapshot: ItemSnapshot, in list: ListModel) -> ItemModel?

    // Bulk check-off (spec 17)
    @discardableResult func markAllBought(in group: GroupModel) -> BulkCheckChange
    @discardableResult func uncheckAll(in group: GroupModel) -> BulkCheckChange
    @discardableResult func uncheckAll(in list: ListModel) -> BulkCheckChange
    func undo(_ change: BulkCheckChange)

    // Link preview cache (spec 06)
    func applyLinkPreview(_ preview: LinkPreview, to item: ItemModel)
    func clearLinkPreview(of item: ItemModel)
}

@MainActor
@Observable
final class PlannerStore: PlannerStoring {

    // MARK: Validation rules

    nonisolated static let quantityRange = 1...999

    /// Trims leading/trailing whitespace; `nil` if nothing is left (DM-12).
    nonisolated static func normalizedName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The name of a list saved with a blank name: "New List" / «Новый список» (BUG-36).
    /// The same in the app and the Share Extension; never numbered.
    nonisolated static var defaultListName: String {
        String(localized: "New List")
    }

    nonisolated static func clampedQuantity(_ quantity: Int) -> Int {
        min(max(quantity, quantityRange.lowerBound), quantityRange.upperBound)
    }

    // MARK: State

    /// Last save error, shown by the UI as a non-blocking message (DM-17).
    private(set) var lastErrorMessage: String?

    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private let now: () -> Date
    /// Reads the user's main currency (spec 07) at the moment a list is created.
    @ObservationIgnored private let mainCurrencyCode: @MainActor () -> String
    /// Moments of success for the App Store review prompt (spec 16 D-12): a list became fully
    /// bought, or was archived. Reported here, where every check-off and archive passes (the
    /// list, an item's details, a future check-off in search: SR-80). Set by the app
    /// (`ReviewPrompter`); `nil` in tests that don't ask and in the Share Extension.
    @ObservationIgnored var onReviewMoment: (@MainActor (ReviewMoment) -> Void)?

    /// Currency copied into new lists: the main currency right now (SC-05).
    var defaultCurrencyCode: String {
        mainCurrencyCode()
    }

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Project2",
        category: "PlannerStore"
    )

    /// - Parameters:
    ///   - context: usually `container.mainContext`; tests pass an in-memory one.
    ///   - mainCurrencyCode: asked on every `createList`, so a changed setting is
    ///     used for the next list without rebuilding the store.
    ///   - now: clock, injectable so tests can control `completedAt` / `createdAt`.
    init(
        context: ModelContext,
        mainCurrencyCode: @escaping @MainActor () -> String,
        now: @escaping () -> Date = { .now }
    ) {
        self.context = context
        self.mainCurrencyCode = mainCurrencyCode
        self.now = now
    }

    /// A store whose new lists always get `defaultCurrencyCode` (tests, previews).
    convenience init(
        context: ModelContext,
        defaultCurrencyCode: String = ListModel.fallbackCurrencyCode,
        now: @escaping () -> Date = { .now }
    ) {
        self.init(context: context, mainCurrencyCode: { defaultCurrencyCode }, now: now)
    }

    func clearError() {
        lastErrorMessage = nil
    }

    /// Saves pending changes. Never crashes: errors are logged and surfaced (DM-17).
    @discardableResult
    func save() -> Bool {
        guard context.hasChanges else { return true }
        do {
            try context.save()
            return true
        } catch {
            Self.logger.error("Saving failed: \(error.localizedDescription, privacy: .public)")
            lastErrorMessage = String(localized: "Couldn't save your changes. Please try again.")
            return false
        }
    }

    // MARK: - Lists

    @discardableResult
    func createList(
        name: String,
        iconName: String? = nil,
        iconKind: ListIconKind = .symbol,
        color: FavoriteColor = .blue,
        isPinned: Bool = false,
        budget: Decimal? = nil,
        currencyCode: String? = nil
    ) -> ListModel {
        let list = ListModel(
            name: Self.normalizedName(name) ?? Self.defaultListName,
            iconName: iconName ?? "cart",
            iconKind: iconKind,
            color: color,
            isPinned: isPinned,
            sortIndex: newListSortIndex(pinned: isPinned),
            budget: Self.validBudget(budget) ?? nil,
            currencyCode: currencyCode ?? defaultCurrencyCode,
            createdAt: now()
        )
        context.insert(list)
        save()
        return list
    }

    /// Creates the list from List Info (spec 03), with the template's empty groups in order.
    @discardableResult
    func createList(from draft: ListDraft) -> ListModel {
        let list = createList(
            name: draft.name,
            iconName: draft.iconName,
            iconKind: draft.iconKind,
            color: draft.color,
            isPinned: draft.isPinned,
            budget: draft.budget,
            currencyCode: draft.currencyCode
        )
        for name in draft.groupNames {
            createGroup(name: name, in: list)
        }
        return list
    }

    /// Applies List Info's ✓ to an existing list in one save (LI-02).
    /// A negative budget keeps the old one; a new currency relabels the list (LI-20).
    func updateList(_ list: ListModel, with draft: ListDraft) {
        list.name = Self.normalizedName(draft.name) ?? Self.defaultListName
        if draft.iconName.isEmpty {
            list.iconName = "cart"
            list.iconKind = .symbol
        } else {
            list.iconName = draft.iconName
            list.iconKind = draft.iconKind
        }
        list.color = draft.color
        if let budget = Self.validBudget(draft.budget) {
            list.budget = budget
        }
        applyCurrency(draft.currencyCode, to: list)
        // An archived list is never pinned (AR-02); List Info hides the toggle for it.
        if list.isPinned != draft.isPinned && !list.isArchived {
            movePin(of: list, to: draft.isPinned)
        }
        save()
    }

    func renameList(_ list: ListModel, to name: String) {
        list.name = Self.normalizedName(name) ?? Self.defaultListName
        save()
    }

    func setIcon(_ iconName: String, kind: ListIconKind, for list: ListModel) {
        if iconName.isEmpty {
            list.iconName = "cart"
            list.iconKind = .symbol
        } else {
            list.iconName = iconName
            list.iconKind = kind
        }
        save()
    }

    func setColor(_ color: FavoriteColor, for list: ListModel) {
        list.color = color
        save()
    }

    /// Rejects a negative budget (the old value stays). `nil` removes the budget.
    @discardableResult
    func setBudget(_ budget: Decimal?, for list: ListModel) -> Bool {
        guard let valid = Self.validBudget(budget) else { return false }
        list.budget = valid
        save()
        return true
    }

    /// Relabels the list in another currency (LI-20): only `currencyCode` changes; item
    /// prices, the budget and the totals keep their numbers (no conversion). Every money
    /// view reads `list.currencyCode`, so it shows the new code at once; it syncs like any
    /// other list edit (LI-22). An unknown code is rejected and the old currency stays.
    @discardableResult
    func setCurrency(_ currencyCode: String, for list: ListModel) -> Bool {
        guard applyCurrency(currencyCode, to: list) else { return false }
        save()
        return true
    }

    /// Sets a valid code without saving; `false` for an unknown code. The same code is a
    /// no-op, so an unchanged List Info doesn't mark the list as edited.
    @discardableResult
    private func applyCurrency(_ currencyCode: String, to list: ListModel) -> Bool {
        guard let code = ListCurrencyChange.validCode(currencyCode) else { return false }
        if list.currencyCode != code {
            list.currencyCode = code
        }
        return true
    }

    /// Pins (last in Pinned, HM-08) or unpins (first in All Lists, HM-26).
    /// An archived list can't be pinned (spec 10: no Pin in the Archive).
    func togglePin(_ list: ListModel) {
        guard !list.isArchived else { return }
        movePin(of: list, to: !list.isPinned)
        save()
    }

    /// `section` must be the lists of one Home section in display order.
    func moveList(in section: [ListModel], fromOffsets source: IndexSet, toOffset destination: Int) {
        applyMove(section, fromOffsets: source, toOffset: destination)
    }

    /// Copies the list with all groups and items (DM-19). Items come back not completed.
    /// The copy is not pinned and comes first in "All Lists" (HM-11). It is always active,
    /// also when the original is archived (AR-04): `ListModel` starts with `archivedAt == nil`.
    @discardableResult
    func duplicateList(_ list: ListModel) -> ListModel {
        let copy = ListModel(
            name: DuplicateText.copyName(of: list.name),
            iconName: list.iconName,
            iconKind: list.iconKind,
            color: list.color,
            isPinned: false,
            sortIndex: newListSortIndex(pinned: false),
            budget: list.budget,
            currencyCode: list.currencyCode,
            createdAt: now()
        )
        context.insert(copy)

        for group in list.sortedGroups {
            let groupCopy = GroupModel(
                name: group.name,
                sortIndex: group.sortIndex,
                budget: group.budget,
                createdAt: group.createdAt
            )
            context.insert(groupCopy)
            groupCopy.list = copy

            for item in group.items ?? [] {
                let itemCopy = ItemModel(
                    name: item.name,
                    quantity: item.quantity,
                    price: item.price,
                    currencyCode: item.currencyCode,
                    exchangeRate: item.exchangeRate,
                    urlString: item.urlString,
                    notes: item.notes,
                    isComplete: false,
                    completedAt: nil,
                    // Kept: a must-have stays one in the copy; only "bought" is reset (spec 11).
                    isMustHave: item.isMustHave,
                    sortIndex: item.sortIndex,
                    createdAt: item.createdAt
                )
                itemCopy.linkTitle = item.linkTitle
                itemCopy.linkHost = item.linkHost
                itemCopy.linkImageData = item.linkImageData
                itemCopy.linkFetchedAt = item.linkFetchedAt
                context.insert(itemCopy)
                itemCopy.group = groupCopy
            }
        }
        save()
        return copy
    }

    /// Moves the list to the Archive (AR-02): `archivedAt = now`, not pinned. Groups, items,
    /// budget, currency, icon and color stay as they are. Archiving an archived list changes
    /// nothing, so its date stays the day it was first archived.
    /// The caller closes the list's screen first (AR-12, `AppNavigation.requestArchive`).
    func archiveList(_ list: ListModel) {
        guard !list.isArchived else { return }
        list.archivedAt = now()
        list.isPinned = false
        save()
        if let moment = ReviewMoment.afterArchive(itemCount: list.allItems.count) {
            onReviewMoment?(moment)
        }
    }

    /// Brings an archived list back (AR-03, AR-06): not pinned and first in "All Lists",
    /// where the user looks for it, like an unpinned list (HM-26) or a copy (HM-11).
    func restoreList(_ list: ListModel) {
        guard list.isArchived else { return }
        let section = lists(pinned: false).filter { $0 !== list }.map(\.sortIndex)
        list.sortIndex = PlannerOrdering.indexBefore(section)
        list.isPinned = false
        list.archivedAt = nil
        save()
    }

    /// Deletes the list with its groups and items (cascade, DM-08), archived or not (AR-05).
    /// The caller must close any screen that shows the list first (DM-18).
    func deleteList(_ list: ListModel) {
        context.delete(list)
        save()
    }

    // MARK: - Groups

    @discardableResult
    func createGroup(name: String, in list: ListModel) -> GroupModel {
        let group = GroupModel(
            name: Self.normalizedName(name) ?? String(localized: "Untitled group"),
            sortIndex: PlannerOrdering.indexAfter((list.groups ?? []).map(\.sortIndex)),
            createdAt: now()
        )
        context.insert(group)
        group.list = list
        save()
        return group
    }

    func renameGroup(_ group: GroupModel, to name: String) {
        group.name = Self.normalizedName(name) ?? String(localized: "Untitled group")
        save()
    }

    func moveGroup(in list: ListModel, fromOffsets source: IndexSet, toOffset destination: Int) {
        applyMove(list.sortedGroups, fromOffsets: source, toOffset: destination)
    }

    /// Deletes the group with its items (cascade, DM-08).
    func deleteGroup(_ group: GroupModel) {
        context.delete(group)
        save()
    }

    // MARK: - Items

    /// Adds an item at the end of the group. Returns `nil` for a blank name (DM-12).
    @discardableResult
    func addItem(
        name: String,
        to group: GroupModel,
        quantity: Int = 1,
        price: Decimal? = nil,
        urlString: String = "",
        notes: String = ""
    ) -> ItemModel? {
        guard let name = Self.normalizedName(name) else { return nil }
        let item = ItemModel(
            name: name,
            quantity: Self.clampedQuantity(quantity),
            price: Self.validPrice(price) ?? nil, // a negative price becomes "no price"
            urlString: ItemLink.normalized(urlString), // "ikea.com" → "https://ikea.com" (LP-06)
            notes: notes,
            sortIndex: PlannerOrdering.indexAfter((group.items ?? []).map(\.sortIndex)),
            createdAt: now()
        )
        context.insert(item)
        item.group = group
        save()
        return item
    }

    /// Applies the item details' ✓ in one save (ID-01). A blank name keeps the old one,
    /// a negative price keeps the old price, the quantity is clamped (DM-12...DM-14).
    /// A different `draft.groupID` of the same list moves the item to the end of that group (ID-08).
    /// The link is stored normalized (LP-06); a different link drops the old preview (LP-10).
    func updateItem(_ item: ItemModel, with draft: ItemDraft) {
        if let name = Self.normalizedName(draft.name) {
            item.name = name
        }
        if let price = Self.validPrice(draft.price) {
            item.price = price
        }
        item.quantity = Self.clampedQuantity(draft.quantity)
        let urlString = ItemLink.normalized(draft.urlString)
        // Compared normalized on both sides: links saved before M5 are stored as typed.
        if urlString != ItemLink.normalized(item.urlString) {
            resetLinkPreview(of: item)
        }
        item.urlString = urlString
        item.notes = draft.notes
        item.isMustHave = draft.isMustHave
        if let groupID = draft.groupID, groupID != item.group?.uuid,
           let target = item.parentList?.groups?.first(where: { $0.uuid == groupID }) {
            item.sortIndex = PlannerOrdering.indexAfter((target.items ?? []).map(\.sortIndex))
            item.group = target
        }
        save()
    }

    /// Adds a new item from the details sheet's draft to `group`. `nil` for a blank name.
    @discardableResult
    func addItem(from draft: ItemDraft, to group: GroupModel) -> ItemModel? {
        let item = addItem(name: draft.name, to: group, quantity: draft.quantity, price: draft.price,
                           urlString: draft.urlString, notes: draft.notes)
        if let item, draft.isMustHave {
            item.isMustHave = true
            save()
        }
        return item
    }

    /// The item saved by the Share Extension (SE-09), at the end of the group, in one save:
    /// quantity 1, the shared link (normalized, not the page's canonical URL), its host and the
    /// cleaned page title as the link preview text. With Safari's picture (B3) the preview is
    /// complete (`linkFetchedAt` set); without it the app fetches it later (`linkFetchedAt == nil`,
    /// LP-01b). `nil` for a blank name or a failed save.
    @discardableResult
    func addSharedItem(name: String, to group: GroupModel, price: Decimal?, urlString: String,
                       pageTitle: String?, isMustHave: Bool, imageData: Data? = nil) -> ItemModel? {
        guard let name = Self.normalizedName(name) else { return nil }
        let link = ItemLink.normalized(urlString)
        let item = ItemModel(
            name: name,
            price: Self.validPrice(price) ?? nil,
            urlString: link,
            isMustHave: isMustHave,
            sortIndex: PlannerOrdering.indexAfter((group.items ?? []).map(\.sortIndex)),
            createdAt: now()
        )
        item.linkHost = ItemLink.displayHost(of: link)
        item.linkTitle = LinkPreview.storedTitle(pageTitle)
        if let imageData {
            // The picture is here already: the app doesn't fetch the preview again (LP-01b).
            item.linkImageData = imageData
            item.linkFetchedAt = now()
        }
        context.insert(item)
        item.group = group
        return save() ? item : nil
    }

    func renameItem(_ item: ItemModel, to name: String) {
        item.name = Self.normalizedName(name) ?? String(localized: "Untitled item")
        save()
    }

    /// Out-of-range values are clamped to 1...999 (DM-13).
    func setQuantity(_ quantity: Int, for item: ItemModel) {
        let clamped = Self.clampedQuantity(quantity)
        guard item.quantity != clamped else { return }
        item.quantity = clamped
        save()
    }

    /// A negative price is rejected and the old value stays; `nil` stays `nil` (DM-14).
    @discardableResult
    func setPrice(_ price: Decimal?, for item: ItemModel) -> Bool {
        guard let valid = Self.validPrice(price) else { return false }
        guard item.price != valid else { return true }
        item.price = valid
        save()
        return true
    }

    /// Sets `completedAt` when checked and clears it when unchecked (DM-16).
    func toggleComplete(_ item: ItemModel) {
        item.isComplete.toggle()
        item.completedAt = item.isComplete ? now() : nil
        save()
        if let items = item.group?.list?.allItems,
           let moment = ReviewMoment.afterToggle(isChecking: item.isComplete, itemCount: items.count,
                                                 completedCount: items.filter(\.isComplete).count) {
            onReviewMoment?(moment)
        }
    }

    /// Marks or unmarks a must-have (spec 11). The order stays as it is (MH-06).
    func toggleMustHave(_ item: ItemModel) {
        item.isMustHave.toggle()
        save()
    }

    /// Moves the item to the end of another group.
    func moveItem(_ item: ItemModel, to group: GroupModel) {
        guard item.group !== group else { return }
        item.sortIndex = PlannerOrdering.indexAfter((group.items ?? []).map(\.sortIndex))
        item.group = group
        save()
    }

    /// Reorders the not-completed items of a group (completed ones are ordered by `completedAt`).
    func moveItems(in group: GroupModel, fromOffsets source: IndexSet, toOffset destination: Int) {
        applyMove(group.incompleteItems, fromOffsets: source, toOffset: destination)
    }

    /// A copy right after the original, not completed (LD-09 context menu).
    @discardableResult
    func duplicateItem(_ item: ItemModel) -> ItemModel? {
        guard let group = item.group else { return nil }
        var snapshot = ItemSnapshot(item)
        snapshot.uuid = UUID()
        snapshot.isComplete = false
        snapshot.completedAt = nil
        snapshot.createdAt = now()
        let following = group.incompleteItems.map(\.sortIndex).filter { $0 > item.sortIndex }.min()
        snapshot.sortIndex = PlannerOrdering.indexBetween(item.sortIndex, following)
            ?? PlannerOrdering.indexAfter((group.items ?? []).map(\.sortIndex))
        let copy = snapshot.makeItem()
        context.insert(copy)
        copy.group = group
        save()
        return copy
    }

    func deleteItem(_ item: ItemModel) {
        context.delete(item)
        save()
    }

    /// Undo of a deletion (LD-09 toast): puts the item back where it was, with all its values.
    /// `nil` when its group is gone in the meantime.
    @discardableResult
    func restoreItem(_ snapshot: ItemSnapshot, in list: ListModel) -> ItemModel? {
        guard let group = list.groups?.first(where: { $0.uuid == snapshot.groupID }) else { return nil }
        let item = snapshot.makeItem()
        context.insert(item)
        item.group = group
        save()
        return item
    }

    // MARK: - Bulk check-off (spec 17)
    //
    // BC-21: these never report a review moment (spec 16 D-12). A bulk check may be a cleanup,
    // not a success, and its Undo toast is on screen. So they set the fields themselves and
    // must not go through `toggleComplete`, where a single check reports the moment.

    /// Marks every not-bought item of the group bought, with one shared `completedAt`; items
    /// bought before keep theirs (BC-01, BC-02). One save (BC-09).
    @discardableResult
    func markAllBought(in group: GroupModel) -> BulkCheckChange {
        applyBulkCheck(.markedBought, to: group.items ?? [])
    }

    /// Unchecks every bought item of the group (BC-04).
    @discardableResult
    func uncheckAll(in group: GroupModel) -> BulkCheckChange {
        applyBulkCheck(.unchecked, to: group.items ?? [])
    }

    /// Unchecks every bought item of every group of the list (BC-03). The items keep their
    /// `sortIndex`, so they return to their planned places (BC-06).
    @discardableResult
    func uncheckAll(in list: ListModel) -> BulkCheckChange {
        applyBulkCheck(.unchecked, to: list.allItems)
    }

    /// The toast's Undo (BC-08): the exact previous `isComplete` / `completedAt` of every changed
    /// item that still exists; a deleted one is skipped. One save. BC-21: no review moment.
    func undo(_ change: BulkCheckChange) {
        guard !change.isEmpty else { return }
        let ids = Array(change.previous.keys)
        let descriptor = FetchDescriptor<ItemModel>(predicate: #Predicate { ids.contains($0.uuid) })
        let items: [ItemModel]
        do {
            items = try context.fetch(descriptor)
        } catch {
            Self.logger.error("Fetching items failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        for item in items {
            guard let previous = change.previous[item.uuid] else { continue }
            item.isComplete = previous.isComplete
            item.completedAt = previous.completedAt
        }
        save()
    }

    /// Changes only the items that need it (BC-07): an operation that changes nothing returns
    /// an empty change and doesn't save. A failed save puts the batch back and leaves the
    /// error message, as `toggleComplete` does (BC-09, DM-17).
    private func applyBulkCheck(_ kind: BulkCheckChange.Kind, to items: [ItemModel]) -> BulkCheckChange {
        let checking = kind == .markedBought
        let targets = items.filter { $0.isComplete != checking }
        guard !targets.isEmpty else { return BulkCheckChange(kind: kind, previous: [:]) }
        let stamp = checking ? now() : nil
        var previous: [UUID: BulkCheckChange.Previous] = [:]
        for item in targets {
            previous[item.uuid] = .init(isComplete: item.isComplete, completedAt: item.completedAt)
            item.isComplete = checking
            item.completedAt = stamp
        }
        guard save() else {
            for item in targets {
                guard let old = previous[item.uuid] else { continue }
                item.isComplete = old.isComplete
                item.completedAt = old.completedAt
            }
            return BulkCheckChange(kind: kind, previous: [:])
        }
        return BulkCheckChange(kind: kind, previous: previous)
    }

    // MARK: - Link preview cache (spec 06 A.1 p.4)

    /// Stores a fetched preview. The host is the one of the user's link (as on the row's chip),
    /// not of the page after redirects; `linkFetchedAt` is set only here, on success.
    func applyLinkPreview(_ preview: LinkPreview, to item: ItemModel) {
        item.linkTitle = LinkPreview.storedTitle(preview.title)
        item.linkHost = ItemLink.displayHost(of: item.urlString)
        item.linkImageData = preview.imageData
        item.linkFetchedAt = now()
        save()
    }

    /// Forgets the preview, so the next trigger fetches it again.
    func clearLinkPreview(of item: ItemModel) {
        guard item.linkFetchedAt != nil || item.linkTitle != nil || item.linkHost != nil
                || item.linkImageData != nil else { return }
        resetLinkPreview(of: item)
        save()
    }

    /// The item with this `uuid`, or `nil` when it is gone (deleted in the meantime).
    func item(withID id: UUID) -> ItemModel? {
        var descriptor = FetchDescriptor<ItemModel>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        do {
            return try context.fetch(descriptor).first
        } catch {
            Self.logger.error("Fetching an item failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Helpers

    /// Clears the four `link*` fields. Doesn't save.
    private func resetLinkPreview(of item: ItemModel) {
        item.linkTitle = nil
        item.linkHost = nil
        item.linkImageData = nil
        item.linkFetchedAt = nil
    }

    /// Active lists of one Home section in display order; archived lists are in no section (AR-07).
    func lists(pinned: Bool) -> [ListModel] {
        let descriptor = FetchDescriptor<ListModel>(predicate: #Predicate {
            $0.isPinned == pinned && $0.archivedAt == nil
        })
        do {
            return PlannerOrdering.sortedLists(try context.fetch(descriptor))
        } catch {
            Self.logger.error("Fetching lists failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// A new list goes first in "All Lists" (HM-03), or last in "Pinned".
    private func newListSortIndex(pinned: Bool) -> Double {
        let section = lists(pinned: pinned).map(\.sortIndex)
        return pinned ? PlannerOrdering.indexAfter(section) : PlannerOrdering.indexBefore(section)
    }

    /// Moves the list into the other Home section. Doesn't save.
    /// A pinned list goes last in Pinned (HM-08); an unpinned one goes first in
    /// All Lists, where the user looks for it right after unpinning (HM-26).
    private func movePin(of list: ListModel, to pinned: Bool) {
        let section = lists(pinned: pinned).filter { $0 !== list }.map(\.sortIndex)
        list.sortIndex = pinned ? PlannerOrdering.indexAfter(section) : PlannerOrdering.indexBefore(section)
        list.isPinned = pinned
    }

    /// `.some(value)` when acceptable (including `nil` = "no price"), `.none` when negative.
    private static func validPrice(_ price: Decimal?) -> Decimal?? {
        guard let price else { return .some(nil) }
        return price < 0 ? .none : .some(price)
    }

    private static func validBudget(_ budget: Decimal?) -> Decimal?? {
        validPrice(budget)
    }

    private func applyMove<Element: SortIndexed>(
        _ section: [Element],
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) {
        let changes = PlannerOrdering.reindexForMove(
            sortIndices: section.map(\.sortIndex),
            fromOffsets: source,
            toOffset: destination
        )
        guard !changes.isEmpty else { return }
        for (offset, index) in changes {
            section[offset].sortIndex = index
        }
        save()
    }
}

/// Models that are ordered by `sortIndex`.
protocol SortIndexed: AnyObject {
    var sortIndex: Double { get set }
}

extension ListModel: SortIndexed {}
extension GroupModel: SortIndexed {}
extension ItemModel: SortIndexed {}
