//
//  SearchPerformanceTests.swift
//  Project2Tests
//
//  Spec 16 SR-51: 200 lists × 10 groups × 10 items = 20,000 items with notes. Building the
//  index takes ≤ 500 ms, matching a 1-character query over it ≤ 200 ms, on the CI simulator.
//
//  Nightly only: timing tests are noisy (M7.6), so the smoke run (every PR) skips this suite
//  with `-skip-testing:Project2Tests/SearchPerformanceTests` (.github/workflows/ci.yml).
//  Run it locally like any other test. Values only: no SwiftData store, so the numbers are
//  the search core's own.
//

import Foundation
import Testing
@testable import Project2

@Suite("Search performance (nightly)", .tags(.search))
struct SearchPerformanceTests {
    static let listCount = 200
    static let groupsPerList = 10
    static let itemsPerGroup = 10

    static let buildLimit: Duration = .milliseconds(500)
    static let matchLimit: Duration = .milliseconds(200)

    /// Realistic names and notes in both scripts, so folding has real work to do.
    static func sources() -> [SearchIndex.ListSource] {
        let words = ["Floor lamp", "Диван угловой", "Kitchen scale", "Стеллаж IKEA", "Café table",
                     "Ёлочные игрушки", "Paint, white", "Обои флизелиновые", "Sofa, red velvet", "Чайник"]
        let notes = ["white oak, 42 cm", "для гостиной, серый", "ask about delivery", "", "размер 180×200"]
        return (0..<listCount).map { list in
            SearchIndex.ListSource(
                info: .init(id: UUID(), name: "Project \(list)", isArchived: list % 10 == 0),
                groups: (0..<groupsPerList).map { group in
                    SearchIndex.GroupSource(id: UUID(), name: "Room \(group)", items: (0..<itemsPerGroup).map { item in
                        let index = list * 100 + group * 10 + item
                        return SearchIndex.ItemSource(
                            id: UUID(), name: "\(words[index % words.count]) \(index)",
                            notes: notes[index % notes.count],
                            host: index % 4 == 0 ? "ikea.com" : nil,
                            isComplete: index % 3 == 0, lineTotal: Decimal(index % 200))
                    })
                })
        }
    }

    @Test("SR-51 building the index of 20,000 items takes ≤ 500 ms; matching 1 character ≤ 200 ms")
    func twentyThousandItems() {
        let sources = Self.sources()
        let clock = ContinuousClock()

        var index = SearchIndex.empty
        let build = clock.measure { index = SearchIndex(sources: sources) }
        #expect(index.items.count == Self.listCount * Self.groupsPerList * Self.itemsPerGroup)
        #expect(build <= Self.buildLimit, "building took \(build)")

        // "a" and "о" match most rows: the worst case is ranking and sorting nearly everything.
        for query in ["a", "о", "z"] {
            var results = SearchResults.none
            let match = clock.measure { results = SearchResults(index: index, query: query) }
            #expect(match <= Self.matchLimit, "matching \"\(query)\" took \(match)")
            _ = results
        }
    }
}
