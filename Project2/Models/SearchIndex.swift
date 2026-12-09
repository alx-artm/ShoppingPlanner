//
//  SearchIndex.swift
//  Project2
//
//  What Home search searches (spec 16 §4, SR-04, SR-50): every list, group and item as a
//  value, with its fields folded once. Built when the data changes, never per keystroke;
//  each keystroke only matches (`SearchResults`).
//
//  Built from value sources in display order, so the pure part needs no SwiftData and the
//  performance test (SR-51) can build 20,000 items without a store. `init(lists:)` takes the
//  models: it puts them in Home order (pinned, then the others, then the archive) and their
//  groups and items in list order (`PlannerOrdering`).
//

import Foundation

struct SearchIndex: Equatable, Sendable {

    // MARK: - Sources (values in display order)

    struct ListSource: Equatable, Sendable {
        var info: ListInfo
        var groups: [GroupSource]
    }

    struct GroupSource: Equatable, Sendable {
        var id: UUID
        var name: String
        var items: [ItemSource]
    }

    struct ItemSource: Equatable, Sendable {
        var id: UUID
        var name: String
        var notes: String = ""
        /// The link's host as the row shows it ("ikea.com"), `nil` without a web link. Never
        /// the path or the query, and never the page title (SR-04).
        var host: String?
        /// The web link, for the result's "Open Link" (SR-18). Not searched.
        var link: URL?
        var isComplete = false
        var isMustHave = false
        /// Price × quantity, `nil` without a price.
        var lineTotal: Decimal?
    }

    /// What a result row shows about its list: name, badge, currency, archive state.
    struct ListInfo: Equatable, Sendable {
        var id: UUID
        var name: String
        var iconName: String = "cart"
        var iconKind: ListIconKind = .symbol
        var color: FavoriteColor = .blue
        var currencyCode: String = ListModel.fallbackCurrencyCode
        var isArchived = false
    }

    // MARK: - Entries

    struct ListEntry: Equatable, Sendable {
        let info: ListInfo
        let name: FoldedText
        /// Position in Home order: the tie-breaker of SR-07.
        let order: Int
    }

    struct GroupEntry: Equatable, Sendable {
        let id: UUID
        let displayName: String
        let name: FoldedText
        /// Index of the group's list in `lists`.
        let list: Int
        let itemCount: Int
        /// Position over all groups: list order, then group order.
        let order: Int
    }

    struct ItemEntry: Equatable, Sendable {
        let source: ItemSource
        let name: FoldedText
        let notes: FoldedText
        let host: FoldedText
        /// Indexes of the item's list in `lists` and group in `groups`.
        let list: Int
        let group: Int
        /// Position over all items: list order, then group order, then item order.
        let order: Int
    }

    let lists: [ListEntry]
    let groups: [GroupEntry]
    let items: [ItemEntry]

    /// Folds every name, note and host once (SR-50). `sources` are in display order.
    init(sources: [ListSource]) {
        var lists: [ListEntry] = []
        var groups: [GroupEntry] = []
        var items: [ItemEntry] = []
        lists.reserveCapacity(sources.count)
        for (listIndex, source) in sources.enumerated() {
            lists.append(ListEntry(info: source.info, name: FoldedText(source.info.name), order: listIndex))
            for group in source.groups {
                let groupIndex = groups.count
                groups.append(GroupEntry(id: group.id, displayName: group.name, name: FoldedText(group.name),
                                         list: listIndex, itemCount: group.items.count, order: groupIndex))
                for item in group.items {
                    items.append(ItemEntry(
                        source: item,
                        name: FoldedText(item.name),
                        notes: item.notes.isEmpty ? FoldedText("") : FoldedText(item.notes),
                        host: FoldedText(item.host ?? ""),
                        list: listIndex, group: groupIndex, order: items.count))
                }
            }
        }
        self.lists = lists
        self.groups = groups
        self.items = items
    }

    static let empty = SearchIndex(sources: [])
}

// MARK: - From the store

extension SearchIndex {
    /// Every list of the store (archived ones too), in Home order: pinned, the others, then
    /// the archive (newest archived first, AR-15); groups and items in list order.
    @MainActor
    init(lists: [ListModel]) {
        self.init(sources: Self.homeOrder(lists).map(Self.source(of:)))
    }

    /// Home order of SR-07's tie-break: pinned lists, then the others (both by `sortIndex`),
    /// then the archived ones, which always come last (AR-20).
    @MainActor
    static func homeOrder(_ lists: [ListModel]) -> [ListModel] {
        let active = lists.filter { !$0.isArchived }
        return PlannerOrdering.sortedLists(active.filter(\.isPinned))
            + PlannerOrdering.sortedLists(active.filter { !$0.isPinned })
            + PlannerOrdering.sortedArchivedLists(lists.filter(\.isArchived))
    }

    @MainActor
    static func source(of list: ListModel) -> ListSource {
        ListSource(
            info: ListInfo(id: list.uuid, name: list.name, iconName: list.iconName, iconKind: list.iconKind,
                           color: list.color, currencyCode: list.currencyCode, isArchived: list.isArchived),
            groups: list.sortedGroups.map { group in
                GroupSource(id: group.uuid, name: group.name, items: group.sortedItems.map { item in
                    // Only a stored link is parsed; most items have none.
                    let link = item.urlString.isEmpty ? nil : ItemLink.url(from: item.urlString)
                    return ItemSource(id: item.uuid, name: item.name, notes: item.notes,
                                      host: link.flatMap(ItemLink.displayHost(of:)), link: link,
                                      isComplete: item.isComplete, isMustHave: item.isMustHave,
                                      lineTotal: item.lineTotal)
                })
            }
        )
    }
}
