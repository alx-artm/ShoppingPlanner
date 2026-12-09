//
//  SearchResultRows.swift
//  Project2
//
//  Rows of Home search results for groups and items (spec 16 SR-11, SR-12). Lists keep their
//  Home row (`ListRowView`, SR-10). The rows draw values from `SearchResults`, never a model,
//  so a result whose item was just deleted can't crash (SR-15).
//
//  The matched part of a name or note is semibold (§5.1): weight, not color, so it reads under
//  Increase Contrast, and VoiceOver doesn't read it. Results of an archived list are dimmed:
//  secondary text, a faded badge and an "Archived" mark (D-13 refinement); the system's
//  secondary style keeps the contrast in light and dark mode.
//

import SwiftUI

/// "📁 Kitchen" over "🏠 Apartment · 12 items" (SR-11).
struct GroupResultRow: View {
    let hit: SearchResults.GroupHit
    let query: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.title3)
                .foregroundStyle(hit.list.color.ink)
                .opacity(hit.list.isArchived ? SearchResultStyle.archivedIconOpacity : 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(SearchResultStyle.emphasized(hit.name, query: query, font: .body))
                    .lineLimit(3)
                    .foregroundStyle(hit.list.isArchived ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                SearchResultListLine(list: hit.list,
                                     text: SearchResultText.groupSubtitle(listName: hit.list.name,
                                                                          itemCount: hit.itemCount))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }
}

/// "★ Kitchen scale   €24.90" over "🏠 Apartment › Kitchen", and the note or the link host
/// when the match is only there (SR-12). Bought: struck through and secondary, as in the list.
struct ItemResultRow: View {
    let hit: SearchResults.ItemHit
    let query: String

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let style = ItemRowStyle(isComplete: hit.item.isComplete)
        let isDimmed = style.isDimmed || hit.list.isArchived
        VStack(alignment: .leading, spacing: 2) {
            nameAndAmountLayout {
                name(style, isDimmed: isDimmed)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // No amount without a price (SR-12).
                if let total = hit.item.lineTotal {
                    Text(verbatim: MoneyFormat.string(total, currencyCode: hit.list.currencyCode, locale: locale))
                        .monospacedDigit()
                        .strikethrough(style.amountStrikethrough)
                        .fixedSize()
                }
            }
            SearchResultListLine(list: hit.list,
                                 text: SearchResultText.itemSubtitle(listName: hit.list.name,
                                                                     groupName: hit.groupName))
            otherFieldLine
        }
        .foregroundStyle(isDimmed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .padding(.vertical, 2)
    }

    /// Name and amount side by side; under each other at accessibility sizes (SR-54).
    private var nameAndAmountLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }

    /// The name with "★ " in front for a must-have, as in the list row (MH-07, MH-08).
    @ViewBuilder
    private func name(_ style: ItemRowStyle, isDimmed: Bool) -> some View {
        let name = Text(SearchResultStyle.emphasized(hit.item.name, query: query, font: .body))
            .strikethrough(style.nameStrikethrough)
        if hit.item.isMustHave {
            let star = Text(Image(systemName: "star.fill"))
                .font(.footnote)
                .foregroundStyle(isDimmed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
            Text("\(star) \(name)")
        } else {
            name
        }
    }

    /// The third line, only when the name didn't match: the note excerpt or the host chip.
    @ViewBuilder
    private var otherFieldLine: some View {
        switch hit.otherField {
        case .notes:
            if let excerpt = SearchResultText.noteExcerpt(hit.item.notes, query: query) {
                Text("Note: \(SearchResultStyle.emphasized(excerpt, query: query, font: .subheadline))",
                     comment: "Home search result: the part of an item's note that matches the search.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        case .host:
            if let host = hit.item.host {
                // The same chip as the list row's (LP-08).
                HStack(spacing: 4) {
                    Image(systemName: "link")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                    Text(SearchResultStyle.emphasized(host, query: query, font: .subheadline))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(.quaternary, in: .capsule)
            }
        case nil:
            EmptyView()
        }
    }
}

/// "🏠 Apartment · 12 items": the list's badge (16 pt) and a text, plus "Archived" for an
/// archived list (D-13 refinement).
struct SearchResultListLine: View {
    let list: SearchIndex.ListInfo
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            ListIconBadge(iconName: list.iconName, iconKind: list.iconKind, color: list.color,
                          diameter: SearchResultStyle.badgeDiameter)
                .grayscale(list.isArchived ? 1 : 0)
                .opacity(list.isArchived ? SearchResultStyle.archivedIconOpacity : 1)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(verbatim: list.isArchived ? SearchResultText.archivedSubtitle(text) : text)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
}

enum SearchResultStyle {
    /// SR-11, SR-12: the list badge on a result's second line.
    static let badgeDiameter: CGFloat = 16
    /// Archived results: faded icon and badge, with secondary text (D-13 refinement).
    static let archivedIconOpacity = 0.5

    /// `text` with the query words semibold (§5.1).
    static func emphasized(_ text: String, query: String, font: Font) -> AttributedString {
        var attributed = AttributedString(text)
        for range in SearchMatcher.highlightRanges(in: text, query: query) {
            if let attributedRange = Range(range, in: attributed) {
                attributed[attributedRange].font = font.weight(.semibold)
            }
        }
        return attributed
    }
}
