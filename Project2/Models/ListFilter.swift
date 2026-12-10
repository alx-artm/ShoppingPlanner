//
//  ListFilter.swift
//  Project2
//
//  Search inside an open list (spec 16 §7, S-2, SR-30…SR-33): which groups and items stay on
//  screen for a query. A pure value, built from the same sources and with the same matcher as
//  Home search (SR-01…SR-04), so the rules are unit-tested without SwiftUI or SwiftData.
//

import Foundation

struct ListFilter: Equatable, Sendable {
    /// A group that stays on screen while filtering.
    struct Group: Equatable, Sendable {
        let id: UUID
        /// The group's name matches, so all its items show (D-7 A, SR-31).
        let matchesName: Bool
        /// The items that stay, in list order (not bought first, then bought; DM-15).
        let itemIDs: [UUID]
    }

    /// The visible groups, in list order. Groups with no match are not here (SR-31).
    let groups: [Group]

    /// Nothing matches: the screen shows "No Results" (SR-36).
    var isEmpty: Bool { groups.isEmpty }

    /// `nil` for a blank query: not filtering, the list shows as usual (SR-05, SR-37).
    /// `groups` are the list's groups in list order with all their items, bought ones too:
    /// a filter ignores "Hide Completed" (SR-33).
    init?(groups: [SearchIndex.GroupSource], query: String) {
        let words = SearchMatcher.words(of: query)
        guard !words.isEmpty else { return nil }
        self.groups = groups.compactMap { group in
            // SR-31, D-7 A: "Kitchen" means "show me the kitchen".
            if SearchMatcher.matchesAll(words, in: FoldedText(group.name)) {
                return Group(id: group.id, matchesName: true, itemIDs: group.items.map(\.id))
            }
            // SR-30: an item matches by its own fields only (name, note, link host; SR-04).
            let items = group.items.filter { item in
                SearchMatcher.matchesAll(words, in: FoldedText(item.name), FoldedText(item.notes),
                                         FoldedText(item.host ?? ""))
            }
            return items.isEmpty ? nil : Group(id: group.id, matchesName: false, itemIDs: items.map(\.id))
        }
    }

    /// The items of `groupID` that stay, `nil` when the whole group is hidden.
    func itemIDs(in groupID: UUID) -> [UUID]? {
        groups.first { $0.id == groupID }?.itemIDs
    }

    /// A Home search result points at something this filter hides: the reveal clears the
    /// list's search first (SR-20).
    func hides(_ target: RevealTarget) -> Bool {
        switch target {
        case .group(let id): !groups.contains { $0.id == id }
        case .item(let id): !groups.contains { $0.itemIDs.contains(id) }
        }
    }

    /// SR-32: while filtering every visible group shows expanded; the stored state (collapsed
    /// or not) is only read, never changed, so collapsed groups are collapsed again after Cancel.
    static func showsExpanded(stored: Bool, isFiltering: Bool) -> Bool {
        isFiltering || stored
    }

    /// SR-36: the row to scroll back to when the search ends, so the full list comes back where
    /// it was. The topmost item row on screen when filtering began; a group header only when
    /// none of its rows was (a collapsed group). A pinned header stays on screen while its rows
    /// scroll under it, so a visible row of the same group wins over it.
    /// `groups`: the list's groups and their items in display order.
    static func topmostVisible(in groups: [(id: UUID, itemIDs: [UUID])],
                               visible: Set<RevealTarget>) -> RevealTarget? {
        for group in groups {
            if let item = group.itemIDs.first(where: { visible.contains(.item($0)) }) {
                return .item(item)
            }
            if visible.contains(.group(group.id)) { return .group(group.id) }
        }
        return nil
    }
}
