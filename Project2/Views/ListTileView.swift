//
//  ListTileView.swift
//  Project2
//
//  A pinned list on Home (spec 02 "Tile", UX_REVIEW §13B), Reminders-style.
//  Always four lines, so tiles of one row have the same height (HM-28):
//  icon circle and the "to buy" number / name / budget / progress bar and percent
//  (or "Empty" / "3 items" without prices). Texts come from `ListStatusText`.
//
//  Only system colors: the tile background is `secondarySystemGroupedBackground`
//  and the list color appears just in the icon circle and the progress tint,
//  so the tile is correct in light and dark mode (BUG-09, HM-17). Red is used
//  only for an over-budget plan, together with ⚠ and words (HM-22).
//

import SwiftUI

struct ListTileView: View {
    let list: ListModel
    /// Highlighted while the list is open in the detail column.
    var isSelected = false

    @Environment(\.locale) private var locale
    /// Keeps the bottom line the same height for a progress bar or a caption.
    @ScaledMetric(relativeTo: .caption) private var footerHeight: CGFloat = 16

    var body: some View {
        let status = ListStatusText(list.summary, currencyCode: list.currencyCode, locale: locale)

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                HomeListIconBadge(list: list)
                Spacer(minLength: 0)
                ToBuyText(status: status)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityIdentifier("home.listCard.toBuy.\(list.name)")
            }

            Text(list.name)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                // VP-01: the name takes the height it needs (up to two lines), so a long name
                // makes the grid row taller instead of being cut to one line ("Подарки на Новы…").
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            // A one-line name leaves the space above the budget, so the budget
            // and the bar line up across a row of tiles.
            Spacer(minLength: 0)

            BudgetText(status: status, form: .short)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("home.listCard.budget.\(list.name)")

            footer(status)
                .frame(minHeight: footerHeight)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Radius.card))
        .overlay {
            if isSelected {
                // The open list's own color (M7.5), as on its screen. Inset and concentric with
                // the tile's corners, like the selected "All Lists" row (BUG-34, BUG-42).
                RoundedRectangle(cornerRadius: SelectionOutline.cornerRadius(inCard: Radius.card),
                                 style: .continuous)
                    .stroke(list.color.ink, lineWidth: SelectionOutline.lineWidth)
                    .padding(SelectionOutline.inset)
            }
        }
        .contentShape(.rect(cornerRadius: Radius.card))
    }

    /// Bar + percent bought (HM-19), or "Empty" / "3 items" without prices (HM-06).
    @ViewBuilder
    private func footer(_ status: ListStatusText) -> some View {
        if let percent = status.percentText {
            HStack(spacing: 6) {
                ProgressView(value: status.barFraction)
                    .tint(list.color.color)
                Text(verbatim: percent)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .accessibilityIdentifier("home.listCard.percent.\(list.name)")
            }
        } else {
            Text(verbatim: status.progressText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Pinned tile grid

// BUG-42: Home used a `Grid` for the tiles. With 3 tiles (a two-line name next to a one-line
// one) the `Grid` measured itself 10 pt shorter than it then placed the tiles (iPad sidebar,
// iOS 26.5: a 296 pt List cell, tiles from y -5 to 301). The cell clips to its bounds, so the
// top of the first row and the bottom of the last were cut, and with them the selected tile's
// outline. `PinnedTileGrid` measures and places with one function, `TileGridGeometry`, so the
// size it reports is the size it fills.

/// Where Home's pinned tiles go: 2 equal columns on every width (HM-02, AD-06), the tiles
/// of one row as tall as the row's tallest (HM-28), a single last tile at half the width.
struct TileGridGeometry: Equatable {
    static let columns = 2

    /// Each tile's frame, in the order of the tiles.
    let frames: [CGRect]
    /// The whole grid.
    let size: CGSize

    /// The width of one column: half of `width` minus the space between the columns.
    static func columnWidth(width: CGFloat, spacing: CGFloat) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// `tileHeights`: each tile's own height at `columnWidth(width:spacing:)`.
    init(width: CGFloat, spacing: CGFloat, tileHeights: [CGFloat]) {
        let columnWidth = Self.columnWidth(width: width, spacing: spacing)
        var frames: [CGRect] = []
        var y: CGFloat = 0
        for rowStart in stride(from: 0, to: tileHeights.count, by: Self.columns) {
            let row = tileHeights[rowStart..<min(rowStart + Self.columns, tileHeights.count)]
            let rowHeight = row.max() ?? 0
            for column in 0..<row.count {
                let x = CGFloat(column) * (columnWidth + spacing)
                frames.append(CGRect(x: x, y: y, width: columnWidth, height: rowHeight))
            }
            y += rowHeight + spacing
        }
        self.frames = frames
        // No space after the last row.
        size = CGSize(width: max(0, width), height: frames.isEmpty ? 0 : y - spacing)
    }
}

/// Home's pinned tiles in 2 columns (HM-02, HM-28), laid out by `TileGridGeometry` (BUG-42).
struct PinnedTileGrid: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width(for: proposal, subviews: subviews)
        return TileGridGeometry(width: width, spacing: spacing,
                                tileHeights: tileHeights(width: width, subviews: subviews)).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = tileHeights(width: bounds.width, subviews: subviews)
        let grid = TileGridGeometry(width: bounds.width, spacing: spacing, tileHeights: heights)
        for (index, subview) in subviews.enumerated() {
            let frame = grid.frames[index]
            // A shorter tile is stretched to the row's height, so tiles of one row are equal
            // (HM-28). The row's tallest tile keeps its ideal layout: offered exactly its ideal
            // height, its stack shrank the scalable "to buy" amount.
            let height = frame.height > heights[index] ? frame.height : nil
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: height))
        }
    }

    /// Each tile's ideal height at the column width.
    private func tileHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let column = ProposedViewSize(width: TileGridGeometry.columnWidth(width: width, spacing: spacing),
                                      height: nil)
        return subviews.map { $0.sizeThatFits(column).height }
    }

    /// The proposed width; without one, two columns of the widest tile's ideal width.
    private func width(for proposal: ProposedViewSize, subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return width }
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(TileGridGeometry.columns) + spacing * CGFloat(TileGridGeometry.columns - 1)
    }
}

/// The budget part of the status: secondary, or red with ⚠ when the plan is over budget (HM-22).
struct BudgetText: View {
    enum Form { case short, full }

    let status: ListStatusText
    let form: Form

    /// The budget words as a `Text`; red with ⚠ when over budget.
    var text: Text {
        let words = form == .short ? status.budgetShort : status.budgetFull
        if status.isOverBudget {
            return Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(words)")
                .foregroundStyle(.red)
        }
        return Text(verbatim: words)
    }

    var body: some View {
        text.foregroundStyle(.secondary)
    }
}

#Preview {
    PinnedTileGrid {
        ListTileView(list: SampleData.shared.alexList, isSelected: true)
        ListTileView(list: SampleData.shared.victoriaList)
        ListTileView(list: SampleData.shared.evaList)
    }
    .padding()
    .background(Color(.systemGroupedBackground))
    .sampleDataEnvironment()
}
