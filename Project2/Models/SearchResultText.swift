//
//  SearchResultText.swift
//  Project2
//
//  The texts of Home search result rows (spec 16 SR-11, SR-12, SR-53, §9): subtitles, the
//  note excerpt and the VoiceOver sentences. Plain values, so they are unit-tested.
//

import Foundation

enum SearchResultText {
    /// Characters of the note shown around the first match (SR-12: "about 40").
    static let noteExcerptLength = 40

    /// SR-12: one line of the note around its first match, "…" where it was cut. Line breaks
    /// become spaces. `nil` when no query word is in the note.
    static func noteExcerpt(_ notes: String, query: String, length: Int = noteExcerptLength) -> String? {
        let flat = notes.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard let match = SearchMatcher.highlightRanges(in: flat, query: query).first else { return nil }
        let matchLength = flat.distance(from: match.lowerBound, to: match.upperBound)
        let before = max(0, (length - matchLength) / 2)
        let start = flat.index(match.lowerBound, offsetBy: -before, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(start, offsetBy: max(length, matchLength), limitedBy: flat.endIndex) ?? flat.endIndex
        var excerpt = String(flat[start..<end]).trimmingCharacters(in: .whitespaces)
        if start > flat.startIndex { excerpt = "…" + excerpt }
        if end < flat.endIndex { excerpt += "…" }
        return excerpt
    }

    /// "Archived" after a result's list (D-13 refinement).
    static var archived: String {
        String(localized: "search.archived", defaultValue: "Archived",
               comment: "Home search result: mark after the list name of a group or item whose list is archived.")
    }

    /// SR-14: "Apartment › Kitchen · Archived": the result's list is archived.
    static func archivedSubtitle(_ subtitle: String) -> String {
        "\(subtitle) · \(archived)"
    }

    /// SR-11: "Apartment · 12 items" under a group result.
    static func groupSubtitle(listName: String, itemCount: Int) -> String {
        String(localized: "search.group.subtitle",
               defaultValue: "\(listName) · \(itemCount) items",
               comment: "Home search result for a group, second line: the list name and the group's item count.")
    }

    /// SR-12: "Apartment › Kitchen" under an item result. Names only, nothing to translate.
    static func itemSubtitle(listName: String, groupName: String) -> String {
        "\(listName) › \(groupName)"
    }

    /// SR-53: "Group, Kitchen, in Apartment, 12 items" (+ ", Archived").
    static func groupAccessibilityLabel(_ hit: SearchResults.GroupHit) -> String {
        let label = String(localized: "search.group.a11y",
                           defaultValue: "Group, \(hit.name), in \(hit.list.name), \(hit.itemCount) items",
                           comment: "VoiceOver label of a group in Home search results: group name, list name, item count.")
        return hit.list.isArchived ? "\(label), \(archived)" : label
    }

    /// SR-53: "Floor lamp, in Apartment, Living room, $129.00" (+ ", Archived"). Bought and
    /// must-have are the row's value, as in the list (`ItemRowText.accessibilityValue`).
    static func itemAccessibilityLabel(_ hit: SearchResults.ItemHit, locale: Locale) -> String {
        var label = String(localized: "search.item.a11y",
                           defaultValue: "\(hit.item.name), in \(hit.list.name), \(hit.groupName)",
                           comment: "VoiceOver label of an item in Home search results: item name, list name, group name.")
        if let total = hit.item.lineTotal {
            label += ", " + MoneyFormat.string(total, currencyCode: hit.list.currencyCode, locale: locale)
        }
        return hit.list.isArchived ? "\(label), \(archived)" : label
    }
}
