//
//  SearchPerformanceTests.swift
//  Project2Tests
//
//  Spec 16 SR-51: 200 lists × 10 groups × 10 items = 20,000 items with notes. Building the
//  index takes ≤ 500 ms, and matching a 1-character query over it takes ≤ 1 s, on the CI
//  simulator. The ≤ 200 ms target for matching is for a real device. Hosted GitHub macOS
//  runners are 3–5× slower than a Mac: run 48729816128 measured 230–460 ms at best of 5. So
//  the CI limit is a regression guard: a 5–10× slowdown still fails it.
//
//  Nightly only: timing tests are noisy (M7.6), so the smoke run (every PR) skips this suite
//  with `-skip-testing:Project2Tests/SearchPerformanceTests` (.github/workflows/ci.yml). The
//  full run skips it in the main unit step too and runs it in its own step, not in parallel
//  with the other ~1,700 tests.
//  Best of N: each step runs `runs` times and the fastest run is compared to the limit
//  (standard benchmarking). Scheduler noise only ever adds time, so the minimum is the
//  closest to the code's own cost: a real regression still makes every run slow.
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
    /// CI-calibrated (see the header); the device target is 200 ms.
    static let matchLimit: Duration = .seconds(1)
    /// How many times each step runs; the fastest one counts.
    static let runs = 5

    /// The fastest of `runs` timings of `work`.
    static func fastest(_ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<runs).map { _ in clock.measure(work) }.min()!
    }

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

    @Test("SR-51 building the index of 20,000 items takes ≤ 500 ms; matching 1 character ≤ 1 s on CI (best of 5)")
    func twentyThousandItems() {
        let sources = Self.sources()

        var index = SearchIndex.empty
        let build = Self.fastest { index = SearchIndex(sources: sources) }
        #expect(index.items.count == Self.listCount * Self.groupsPerList * Self.itemsPerGroup)
        #expect(build <= Self.buildLimit, "building took \(build) at best of \(Self.runs)")

        // "a" and "о" match most rows: the worst case is ranking and sorting nearly everything.
        for query in ["a", "о", "z"] {
            var results = SearchResults.none
            let match = Self.fastest { results = SearchResults(index: index, query: query) }
            #expect(match <= Self.matchLimit, "matching \"\(query)\" took \(match) at best of \(Self.runs)")
            _ = results
        }
    }
}
