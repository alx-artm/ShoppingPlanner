//
//  SearchIndexCache.swift
//  Project2
//
//  Keeps Home's `SearchIndex` between keystrokes (spec 16 SR-50): the index is built once per
//  data change, and each keystroke only matches.
//
//  "Data changed" comes from Observation: the index is built inside
//  `withObservationTracking`, so reading every name, note, link, state and relationship
//  registers them, and the first change to any of them marks the index stale. SwiftData
//  models are `Observable`, so this covers edits here, on the iPad detail column next to the
//  results, and changes merged into the main context (iCloud). A new or deleted list changes
//  the `@Query` array, which is compared by id.
//
//  The stale mark also bumps `version`, an observed property the view reads, so the results
//  are recomputed even when the view itself read nothing that changed.
//

import Foundation
import Observation
import SwiftData
import Synchronization

@MainActor
@Observable
final class SearchIndexCache {
    /// Changes whenever the cached index goes stale: views reading the index re-render.
    private(set) var version = 0

    /// How many times the index was built (for tests).
    @ObservationIgnored private(set) var buildCount = 0

    @ObservationIgnored private var index: SearchIndex?
    /// The last results and what they were made from, so a re-render with the same index and
    /// query doesn't match again, and the same query keeps its order (SR-73).
    @ObservationIgnored private var lastResults: SearchResults?
    @ObservationIgnored private var lastResultsBuild = -1
    @ObservationIgnored private var listIDs: [PersistentIdentifier] = []
    /// Set by the observation callback, which may run on another thread than the main actor.
    @ObservationIgnored private let staleFlag = StaleFlag()

    init() {}

    /// The index is out of date and will be rebuilt by the next `index(for:)`.
    var isStale: Bool { index == nil || staleFlag.isSet }

    /// The index of `lists`, rebuilt only when they changed since the last call.
    func index(for lists: [ListModel]) -> SearchIndex {
        _ = version // Re-render the caller when the index goes stale.
        let ids = lists.map(\.persistentModelID)
        if let index, !staleFlag.isSet, ids == listIDs { return index }

        staleFlag.reset()
        let flag = staleFlag
        let built = withObservationTracking {
            SearchIndex(lists: lists)
        } onChange: { [weak self] in
            // Called once, before the first change is applied: mark at once, re-render after.
            flag.set()
            Task { @MainActor in self?.version &+= 1 }
        }
        index = built
        listIDs = ids
        buildCount += 1
        return built
    }
}

extension SearchIndexCache {
    /// The results of `query` over `lists`: matched again only when the index or the query
    /// changed, and with the same query in the order the rows already had (SR-73).
    func results(for lists: [ListModel], query: String) -> SearchResults {
        let words = SearchMatcher.words(of: query)
        guard !words.isEmpty else {
            lastResults = nil
            return .none
        }
        let current = index(for: lists)
        if let lastResults, lastResults.words == words, lastResultsBuild == buildCount {
            return lastResults
        }
        let results = SearchResults(index: current, words: words).keepingOrder(of: lastResults)
        lastResults = results
        lastResultsBuild = buildCount
        return results
    }
}

/// A thread-safe "stale" mark for the observation callback.
private final class StaleFlag: Sendable {
    private let value = Atomic<Bool>(false)

    var isSet: Bool { value.load(ordering: .acquiring) }
    func set() { value.store(true, ordering: .releasing) }
    func reset() { value.store(false, ordering: .releasing) }
}
