//
//  SearchResults.swift
//  Project2
//
//  Home search results (spec 16 §4–§5): the matches of one query over a `SearchIndex`, in
//  sections Lists · Groups · Items · In Archive (SR-09), each ranked (SR-07). Values only:
//  a row never reads a model that may have been deleted meanwhile (SR-15).
//

import Foundation

struct SearchResults: Equatable, Sendable {

    struct ListHit: Equatable, Sendable, Identifiable {
        let list: SearchIndex.ListInfo
        let rank: SearchRank
        var id: UUID { list.id }
    }

    struct GroupHit: Equatable, Sendable, Identifiable {
        let id: UUID
        let name: String
        let list: SearchIndex.ListInfo
        let itemCount: Int
        let rank: SearchRank
    }

    struct ItemHit: Equatable, Sendable, Identifiable {
        let item: SearchIndex.ItemSource
        let list: SearchIndex.ListInfo
        let groupID: UUID
        let groupName: String
        let rank: SearchRank
        /// Where the match is when it is not in the name (SR-12's third line), else `nil`.
        let otherField: OtherField?
        var id: UUID { item.id }
    }

    /// An item matched only outside its name: the note wins over the host (SR-12).
    enum OtherField: Equatable, Sendable {
        case notes
        case host
    }

    /// The sections that have results, in their fixed order (SR-09).
    enum Section: Equatable, Sendable, CaseIterable {
        case lists, groups, items, archive
    }

    /// The folded query words: two results are of the same query when these are equal (SR-73).
    let words: [FoldedText]

    private(set) var lists: [ListHit] = []
    private(set) var groups: [GroupHit] = []
    private(set) var items: [ItemHit] = []
    /// SR-14: everything whose list is archived, in this order inside "In Archive".
    private(set) var archivedLists: [ListHit] = []
    private(set) var archivedGroups: [GroupHit] = []
    private(set) var archivedItems: [ItemHit] = []

    /// The query is not blank (SR-05).
    var isSearching: Bool { !words.isEmpty }

    /// Nothing matches anywhere: Home shows `ContentUnavailableView.search` (SR-09).
    var isEmpty: Bool { sections.isEmpty }

    var hasArchivedResults: Bool {
        !(archivedLists.isEmpty && archivedGroups.isEmpty && archivedItems.isEmpty)
    }

    /// SR-09: Lists, Groups, Items, In Archive; an empty one is left out.
    var sections: [Section] {
        Section.allCases.filter { section in
            switch section {
            case .lists: !lists.isEmpty
            case .groups: !groups.isEmpty
            case .items: !items.isEmpty
            case .archive: hasArchivedResults
            }
        }
    }

    /// Matches `query` over `index`. A blank query gives no results and `isSearching == false`.
    init(index: SearchIndex, query: String) {
        self.init(index: index, words: SearchMatcher.words(of: query))
    }

    init(index: SearchIndex, words: [FoldedText]) {
        self.words = words
        guard !words.isEmpty else { return }

        // Lists and groups: by name only (SR-04).
        var lists: [ListHit] = []
        for entry in index.lists where SearchMatcher.matchesAll(words, in: entry.name) {
            lists.append(ListHit(list: entry.info, rank: SearchMatcher.rank(name: entry.name, words: words)))
        }
        var groups: [(hit: GroupHit, order: Int)] = []
        for entry in index.groups where SearchMatcher.matchesAll(words, in: entry.name) {
            let hit = GroupHit(id: entry.id, name: entry.displayName, list: index.lists[entry.list].info,
                               itemCount: entry.itemCount, rank: SearchMatcher.rank(name: entry.name, words: words))
            groups.append((hit, entry.order))
        }
        // Items: name, note, host (SR-04). Never because the group or list name matches (SR-08).
        var items: [(hit: ItemHit, order: Int)] = []
        for entry in index.items where SearchMatcher.matchesAll(words, in: entry.name, entry.notes, entry.host) {
            let rank = SearchMatcher.rank(name: entry.name, words: words)
            var otherField: OtherField?
            if rank == .otherField {
                otherField = words.contains(where: entry.notes.contains) ? .notes : .host
            }
            let group = index.groups[entry.group]
            let hit = ItemHit(item: entry.source, list: index.lists[entry.list].info, groupID: group.id,
                              groupName: group.displayName, rank: rank, otherField: otherField)
            items.append((hit, entry.order))
        }

        // SR-07: rank, then (items) not bought before bought, then Home / list order.
        // `index.lists` is in Home order, so a list's position is its tie-breaker.
        let listOrder = Dictionary(uniqueKeysWithValues: index.lists.map { ($0.info.id, $0.order) })
        lists.sort { ($0.rank, listOrder[$0.id] ?? 0) < ($1.rank, listOrder[$1.id] ?? 0) }
        groups.sort { ($0.hit.rank, $0.order) < ($1.hit.rank, $1.order) }
        items.sort { lhs, rhs in
            if lhs.hit.rank != rhs.hit.rank { return lhs.hit.rank < rhs.hit.rank }
            if lhs.hit.item.isComplete != rhs.hit.item.isComplete { return !lhs.hit.item.isComplete }
            return lhs.order < rhs.order
        }

        // SR-14: an archived list's content goes to "In Archive", never to the type sections.
        self.lists = lists.filter { !$0.list.isArchived }
        self.groups = groups.map(\.hit).filter { !$0.list.isArchived }
        self.items = items.map(\.hit).filter { !$0.list.isArchived }
        archivedLists = lists.filter(\.list.isArchived)
        archivedGroups = groups.map(\.hit).filter(\.list.isArchived)
        archivedItems = items.map(\.hit).filter(\.list.isArchived)
    }

    /// SR-07, SR-73: the order is set when the query changes, not when the data does. With the
    /// same query as `previous`, a row that was there keeps its place (a row ticked as bought
    /// doesn't move); a row that matches for the first time goes to the end of its section; a
    /// row that no longer matches is gone. With another query this is `self`, freshly ranked.
    func keepingOrder(of previous: SearchResults?) -> SearchResults {
        guard let previous, previous.words == words else { return self }
        var result = self
        result.lists = Self.stable(lists, previous: previous.lists)
        result.groups = Self.stable(groups, previous: previous.groups)
        result.items = Self.stable(items, previous: previous.items)
        result.archivedLists = Self.stable(archivedLists, previous: previous.archivedLists)
        result.archivedGroups = Self.stable(archivedGroups, previous: previous.archivedGroups)
        result.archivedItems = Self.stable(archivedItems, previous: previous.archivedItems)
        return result
    }

    private static func stable<Hit: Identifiable>(_ hits: [Hit], previous: [Hit]) -> [Hit] where Hit.ID == UUID {
        let position = Dictionary(previous.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = hits.filter { position[$0.id] != nil }
            .sorted { position[$0.id, default: 0] < position[$1.id, default: 0] }
        return kept + hits.filter { position[$0.id] == nil }
    }

    static let none = SearchResults(index: .empty, words: [])

    /// SR-50: results follow the search field this long after the last key (each key cancels
    /// the wait), so fast typing matches once.
    static let typingPause: Duration = .milliseconds(150)
}
