//
//  SearchMatcher.swift
//  Project2
//
//  The matching rules of search (spec 16 §4, SR-01…SR-07): pure functions on strings, with
//  no SwiftUI or SwiftData, so they are unit-tested on their own and can move into a
//  package later (ROADMAP B7).
//
//  Text is folded once (case, diacritics, width; SR-01) when the index is built, and every
//  keystroke only compares bytes: a folded text is kept as its UTF-8 bytes, and a query word
//  is found with a plain byte search. UTF-8 is self-synchronizing, so a match never starts in
//  the middle of a character.
//

import Foundation

/// A text folded for search: lowercased, without diacritics, half-width, as UTF-8 bytes.
struct FoldedText: Equatable, Hashable, Sendable {
    let bytes: [UInt8]

    init(_ text: String) {
        bytes = Array(SearchMatcher.fold(text).utf8)
    }

    var isEmpty: Bool { bytes.isEmpty }

    /// The byte offset of the first occurrence of `word` at or after `start`, `nil` when none.
    func firstOffset(of word: FoldedText, from start: Int = 0) -> Int? {
        let needle = word.bytes
        let count = bytes.count
        guard !needle.isEmpty else { return start <= count ? start : nil }
        guard start >= 0, needle.count <= count - start else { return nil }
        return bytes.withUnsafeBufferPointer { haystack -> Int? in
            needle.withUnsafeBufferPointer { needle -> Int? in
                guard let base = haystack.baseAddress, let needleBase = needle.baseAddress else { return nil }
                let first = Int32(needle[0])
                let last = count - needle.count
                var offset = start
                while offset <= last {
                    // memchr finds the next candidate first byte much faster than a loop.
                    guard let hit = memchr(base + offset, first, last - offset + 1) else { return nil }
                    let candidate = base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                    if memcmp(base + candidate, needleBase, needle.count) == 0 { return candidate }
                    offset = candidate + 1
                }
                return nil
            }
        }
    }

    func contains(_ word: FoldedText) -> Bool {
        firstOffset(of: word) != nil
    }

    func hasPrefix(_ word: FoldedText) -> Bool {
        bytes.starts(with: word.bytes)
    }

    /// `word` occurs at the start of a word: at the beginning, or after a character that is
    /// neither a letter nor a digit ("floor lamp", "Sofa,red", "«лампа").
    func containsAtWordStart(_ word: FoldedText) -> Bool {
        var start = 0
        while let offset = firstOffset(of: word, from: start) {
            if isWordStart(offset) { return true }
            start = offset + 1
        }
        return false
    }

    private func isWordStart(_ offset: Int) -> Bool {
        guard offset > 0 else { return true }
        // Back to the first byte of the previous character (UTF-8 continuation bytes are 10xxxxxx).
        var lead = offset - 1
        while lead > 0, bytes[lead] & 0b1100_0000 == 0b1000_0000 { lead -= 1 }
        let previous = String(decoding: bytes[lead..<offset], as: UTF8.self)
        guard let scalar = previous.unicodeScalars.first else { return true }
        return !(scalar.properties.isAlphabetic || scalar.properties.numericType != nil)
    }
}

/// How well a result's name matches (SR-07), best first. Lists and groups are matched by their
/// name only, so only items can be `.otherField`.
enum SearchRank: Int, Comparable, Sendable {
    /// The name starts with the (first) query word: "lamp" → "Lamp, floor".
    case namePrefix
    /// A word of the name starts with a query word: "lamp" → "Floor lamp".
    case wordPrefix
    /// The name contains a query word mid-word: "amp" → "Floor lamp".
    case nameContains
    /// Matched only in the note or the link host (items).
    case otherField

    static func < (lhs: SearchRank, rhs: SearchRank) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum SearchMatcher {
    /// SR-01: case-, diacritic- and width-insensitive. "cafe" finds "Café", "елка" finds "Ёлка".
    /// Known and accepted: "й" folds to "и" too, as in HM-13.
    static let foldingOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// The folded form of `text`. No locale: a Russian name is found from the English UI and
    /// the other way round (SR-61). Composed (NFC), so the index and the query agree byte by byte.
    static func fold(_ text: String) -> String {
        text.folding(options: foldingOptions, locale: nil).precomposedStringWithCanonicalMapping
    }

    /// SR-03, SR-05: the words of a query, folded. Split on whitespace; words of punctuation
    /// only ("-", "…") are dropped. Empty for a blank query, which means "not searching".
    static func words(of query: String) -> [FoldedText] {
        query.split(whereSeparator: \.isWhitespace)
            .filter { !$0.allSatisfy(\.isPunctuation) }
            .map { FoldedText(String($0)) }
            .filter { !$0.isEmpty }
    }

    /// SR-03: every word is found in at least one of `fields` (one word may match the name,
    /// another the note). No words: no match (not searching is not a match).
    static func matchesAll(_ words: [FoldedText], in fields: FoldedText...) -> Bool {
        matchesAll(words, inFields: fields)
    }

    static func matchesAll(_ words: [FoldedText], inFields fields: [FoldedText]) -> Bool {
        guard !words.isEmpty else { return false }
        return words.allSatisfy { word in fields.contains { $0.contains(word) } }
    }

    /// SR-07: how well `name` matches, for a result already known to match.
    static func rank(name: FoldedText, words: [FoldedText]) -> SearchRank {
        if let first = words.first, name.hasPrefix(first) { return .namePrefix }
        if words.contains(where: { name.containsAtWordStart($0) }) { return .wordPrefix }
        if words.contains(where: { name.contains($0) }) { return .nameContains }
        return .otherField
    }

    /// A name (of a list) matches the query: HM-13, now with several words (SR-03). A blank
    /// query matches everything, so Home without a query shows all its lists.
    static func matches(_ name: String, query: String) -> Bool {
        let words = words(of: query)
        guard !words.isEmpty else { return true }
        return matchesAll(words, in: FoldedText(name))
    }

    /// Where the query words are in `text` (the original, unfolded string), for the semibold
    /// emphasis of a result (spec 16 §5.1). Every occurrence of every word; overlapping ranges
    /// are merged, in text order.
    static func highlightRanges(in text: String, query: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for word in query.split(whereSeparator: \.isWhitespace) where !word.allSatisfy(\.isPunctuation) {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(of: word, options: foldingOptions, range: searchStart..<text.endIndex) {
                ranges.append(range)
                searchStart = range.upperBound
            }
        }
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for range in ranges {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}
