//
//  SearchMatcherTests.swift
//  Project2Tests
//
//  Spec 16 §4: folding (SR-01), substring (SR-02), several words (SR-03), the query
//  words (SR-05, SR-06), ranking of a name (SR-07), Cyrillic and Latin in any UI
//  language (SR-61) and the ranges of the semibold emphasis (§5.1).
//

import Foundation
import Testing
@testable import Project2

@Suite("Search matcher", .tags(.search))
struct SearchMatcherTests {

    struct Case: CustomTestStringConvertible, Sendable {
        let text: String
        let query: String
        let matches: Bool
        var testDescription: String { "\"\(query)\" in \"\(text)\" → \(matches)" }
    }

    nonisolated static let cases: [Case] = [
        // SR-01: case, diacritics, width.
        Case(text: "Café", query: "cafe", matches: true),
        Case(text: "Cafe", query: "CAFÉ", matches: true),
        Case(text: "sofa", query: "SOFA", matches: true),
        Case(text: "ＳＯＦＡ", query: "sofa", matches: true),
        Case(text: "sofa", query: "ｓｏｆａ", matches: true),
        Case(text: "Ёлка", query: "елка", matches: true),
        Case(text: "Елка", query: "ёлка", matches: true),
        // Known side effect, accepted for consistency with HM-13: "й" folds to "и".
        Case(text: "мой", query: "мои", matches: true),
        // SR-02: substring, not prefix.
        Case(text: "Floor lamp", query: "lamp", matches: true),
        Case(text: "Диваны угловые", query: "диван", matches: true),
        Case(text: "Floor lamp", query: "lamps", matches: false),
        // SR-03: all words, any order; punctuation-only words are dropped.
        Case(text: "Sofa, red velvet", query: "red sofa", matches: true),
        Case(text: "Sofa, red velvet", query: "  red   SOFA ", matches: true),
        Case(text: "Sofa, red velvet", query: "red sofa blue", matches: false),
        Case(text: "Sofa, red velvet", query: "sofa - …", matches: true),
        // SR-06: one character is enough.
        Case(text: "Kitchen", query: "k", matches: true),
        Case(text: "Кухня", query: "к", matches: true),
        Case(text: "台所", query: "所", matches: true),
        // SR-61, SR-62: Cyrillic and Latin, mixed-script names found by either part.
        Case(text: "IKEA стеллаж", query: "стеллаж", matches: true),
        Case(text: "IKEA стеллаж", query: "ikea", matches: true),
        Case(text: "Диван", query: "ДИВ", matches: true),
        Case(text: "Trip 🏖️", query: "🏖️", matches: true),
    ]

    @Test("SR-01…SR-03, SR-06, SR-61 matching", arguments: cases)
    func matching(_ c: Case) {
        #expect(SearchMatcher.matches(c.text, query: c.query) == c.matches)
    }

    @Test("SR-05 a blank or punctuation-only query has no words: not searching",
          arguments: ["", "   ", "\n\t", " - ", "…"])
    func blankQuery(_ query: String) {
        #expect(SearchMatcher.words(of: query).isEmpty)
        // HM-13: Home without a query shows every list.
        #expect(SearchMatcher.matches("Anything", query: query))
    }

    @Test("SR-03 words are split on whitespace and folded")
    func words() {
        #expect(SearchMatcher.words(of: " Red\tSOFA ") == [FoldedText("red"), FoldedText("sofa")])
    }

    @Test("SR-03 one word may match the name and another the note")
    func wordsAcrossFields() {
        let words = SearchMatcher.words(of: "sofa oak")
        #expect(SearchMatcher.matchesAll(words, in: FoldedText("Sofa"), FoldedText("white oak legs")))
        #expect(!SearchMatcher.matchesAll(words, in: FoldedText("Sofa"), FoldedText("pine legs")))
        #expect(!SearchMatcher.matchesAll([], in: FoldedText("Sofa")), "no words: no match")
    }

    @Test("SR-01 the index is folded once, so a folded text compares bytes")
    func foldedBytes() {
        #expect(FoldedText("Café") == FoldedText("CAFE"))
        #expect(FoldedText("Ёлка") == FoldedText("елка"))
        // A decomposed "é" (e + U+0301) and a composed one fold to the same bytes.
        #expect(FoldedText("Cafe\u{301}") == FoldedText("Caf\u{E9}"))
    }

    @Test("byte search finds every position, never past the end")
    func byteSearch() {
        let text = FoldedText("abcabc")
        #expect(text.firstOffset(of: FoldedText("abc")) == 0)
        #expect(text.firstOffset(of: FoldedText("abc"), from: 1) == 3)
        #expect(text.firstOffset(of: FoldedText("abc"), from: 4) == nil)
        #expect(text.firstOffset(of: FoldedText("abcabcd")) == nil)
        #expect(FoldedText("").firstOffset(of: FoldedText("a")) == nil)
    }

    // MARK: - SR-07 rank of a name

    struct RankCase: CustomTestStringConvertible, Sendable {
        let name: String
        let query: String
        let rank: SearchRank
        var testDescription: String { "\"\(query)\" in \"\(name)\" → \(rank)" }
    }

    nonisolated static let rankCases: [RankCase] = [
        RankCase(name: "Lamp, floor", query: "lamp", rank: .namePrefix),
        RankCase(name: "Floor lamp", query: "lamp", rank: .wordPrefix),
        RankCase(name: "Sofa,red", query: "red", rank: .wordPrefix),
        RankCase(name: "«Лампа» настольная", query: "лампа", rank: .wordPrefix),
        RankCase(name: "Floor lamp", query: "amp", rank: .nameContains),
        RankCase(name: "Стеллаж", query: "ллаж", rank: .nameContains),
        RankCase(name: "Chair", query: "oak", rank: .otherField),
        RankCase(name: "Red sofa", query: "sofa red", rank: .wordPrefix),
    ]

    @Test("SR-07 name rank: prefix, word start, mid-word, other field", arguments: rankCases)
    func rank(_ c: RankCase) {
        #expect(SearchMatcher.rank(name: FoldedText(c.name), words: SearchMatcher.words(of: c.query)) == c.rank)
    }

    @Test("SR-07 ranks are ordered best first")
    func rankOrder() {
        #expect(SearchRank.namePrefix < .wordPrefix)
        #expect(SearchRank.wordPrefix < .nameContains)
        #expect(SearchRank.nameContains < .otherField)
    }

    // MARK: - §5.1 emphasis

    @Test("§5.1 the emphasis covers every match in the original text, merged")
    func highlightRanges() {
        let text = "Café lamp, CAFÉ"
        let ranges = SearchMatcher.highlightRanges(in: text, query: "cafe")
        #expect(ranges.map { String(text[$0]) } == ["Café", "CAFÉ"])

        let overlap = SearchMatcher.highlightRanges(in: "Floor lamp", query: "lam amp")
        #expect(overlap.map { String("Floor lamp"[$0]) } == ["lamp"])
        #expect(SearchMatcher.highlightRanges(in: "Sofa", query: "  ").isEmpty)
    }
}
