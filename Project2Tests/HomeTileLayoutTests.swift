//
//  HomeTileLayoutTests.swift
//  Project2Tests
//
//  VP-01 (visual polish audit, spec 02 HM-28): a pinned tile shows a long name on up to two
//  lines. Two tiles sit in a `PinnedTileGrid` row like on Home, with the amounts of the
//  Russian App Store demo (a wide "478 000 ₽" next to the long name), and the row is measured
//  at every width from an iPhone SE to a 6.9" iPhone: a name that doesn't fit one line must
//  make the row one name line taller than a short name does.
//
//  BUG-42: the grid's measured height must be the height it places its tiles in (the List
//  cell is sized from it and clips), also with an odd number of tiles.
//

import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import Project2

@MainActor
@Suite("Home tile layout", .tags(.home))
struct HomeTileLayoutTests {
    let container: ModelContainer

    init() throws {
        container = try Persistence.makeInMemoryContainer()
    }

    /// A list with one item of `price` roubles.
    private func list(_ name: String, price: Decimal, budget: Decimal?) -> ListModel {
        let context = container.mainContext
        let list = ListModel(name: name, iconName: "gift", color: .green, isPinned: true,
                             budget: budget, currencyCode: "RUB")
        let group = GroupModel(name: "Group")
        let item = ItemModel(name: "Item", price: price)
        context.insert(list)
        context.insert(group)
        context.insert(item)
        group.list = list
        item.group = group
        return list
    }

    /// The height of a Home-like row of two tiles, `width` wide, the first one named `name`.
    private func rowHeight(firstName name: String, width: CGFloat) -> CGFloat {
        let first = list(name, price: 31_300, budget: 60_000)
        let second = list("Ремонт кухни", price: 478_000, budget: 450_000)
        let grid = PinnedTileGrid(spacing: 12) {
            ListTileView(list: first)
            ListTileView(list: second)
        }
        .frame(width: width)
        // A List row asks for the ideal height, like Home's pinned section.
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .environment(\.dynamicTypeSize, .large)
        let host = UIHostingController(rootView: grid)
        return host.sizeThatFits(in: CGSize(width: width, height: 2_000)).height
    }

    private var headlineFont: UIFont {
        UIFont.preferredFont(forTextStyle: .headline,
                             compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    }

    @Test("VP-01 a long Russian name that doesn't fit one line takes two lines on a tile")
    func longNameWraps() {
        let long = "Подарки на Новый год"
        let longWidth = ceil((long as NSString).size(withAttributes: [.font: headlineFont]).width)
        var cut: [Int] = []
        for width in stride(from: 343, through: 402, by: 1) {
            // 12 pt between the tiles, 12 pt padding on each side of a tile.
            let textWidth = (CGFloat(width) - 12) / 2 - 24
            guard longWidth > textWidth + 1 else { continue }
            let difference = rowHeight(firstName: long, width: CGFloat(width))
                - rowHeight(firstName: "Подарки", width: CGFloat(width))
            if difference < headlineFont.lineHeight - 1 { cut.append(width) }
        }
        #expect(cut.isEmpty, "the name was cut to one line at grid widths \(cut)")
    }

    /// Where `grid` puts each tile when it gets exactly the height it asked for, as the List
    /// cell gives it (BUG-42), and that size. English, the default text size.
    private func placedTiles(_ grid: some View, width: CGFloat) throws -> (size: CGSize, frames: [String: CGRect]) {
        let log = TileFrameLog()
        let content = grid
            .coordinateSpace(.named(TileFrameLog.space))
            .environment(log)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.dynamicTypeSize, .large)
        // The List cell asks for the ideal height at its width...
        let measured = UIHostingController(rootView: content.frame(width: width)
            .fixedSize(horizontal: false, vertical: true))
            .sizeThatFits(in: CGSize(width: width, height: 2_000))
        // ...and then gives exactly that.
        let host = UIHostingController(rootView: content.frame(width: width, height: measured.height))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = CGRect(origin: .zero, size: measured)
        host.view.layoutIfNeeded()
        return (measured, log.frames)
    }

    /// The App Store demo's pinned lists (iPad P1): a two-line name next to a one-line one.
    private func demoTiles() -> [ListModel] {
        [list("Christmas Gifts", price: 313, budget: 371),
         list("Kitchen Renovation", price: 4_780, budget: 4_500),
         list("Trip to Lisbon", price: 610, budget: 700)]
    }

    @Test("BUG-42 three tiles, a two-line name: every tile stays inside the height the grid asked for",
          arguments: [328, 343, 361, 402] as [CGFloat])
    func oddTileCountFitsItsSize(width: CGFloat) throws {
        let tiles = demoTiles()
        let placed = try placedTiles(PinnedTileGrid(spacing: 12) {
            ForEach(tiles) { ListTileView(list: $0).logFrame(named: $0.name) }
        }, width: width)

        #expect(placed.frames.count == 3)
        for (name, frame) in placed.frames {
            #expect(frame.minY >= -0.5 && frame.maxY <= placed.size.height + 0.5,
                    "\(name) at \(frame) sticks out of the grid's \(placed.size)")
        }
        // HM-28: the tiles of the first row are equal; the third is alone, at half the width.
        let first = placed.frames["Christmas Gifts"]
        #expect(first?.height == placed.frames["Kitchen Renovation"]?.height)
        #expect(placed.frames["Trip to Lisbon"]?.width == first?.width)
    }
}

/// Each tile's frame in the grid, for `placedTiles(_:width:)`.
@MainActor @Observable
private final class TileFrameLog {
    nonisolated static let space = "tileGrid"
    var frames: [String: CGRect] = [:]
}

private extension View {
    func logFrame(named name: String) -> some View {
        modifier(TileFrameLogger(name: name))
    }
}

private struct TileFrameLogger: ViewModifier {
    let name: String
    @Environment(TileFrameLog.self) private var log

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TileFrameLog.space)) } action: { frame in
            log.frames[name] = frame
        }
    }
}

@Suite("Pinned tile grid geometry (BUG-42)", .tags(.home))
struct TileGridGeometryTests {
    @Test("two equal columns with the spacing between them; never negative")
    func columnWidth() {
        #expect(TileGridGeometry.columnWidth(width: 328, spacing: 12) == 158)
        #expect(TileGridGeometry.columnWidth(width: 12, spacing: 12) == 0)
        #expect(TileGridGeometry.columnWidth(width: 0, spacing: 12) == 0)
    }

    @Test("no tiles: no height")
    func empty() {
        let grid = TileGridGeometry(width: 328, spacing: 12, tileHeights: [])
        #expect(grid.frames.isEmpty)
        #expect(grid.size == CGSize(width: 328, height: 0))
    }

    @Test("a single tile keeps half the width, in the first column")
    func singleTile() {
        let grid = TileGridGeometry(width: 328, spacing: 12, tileHeights: [142])
        #expect(grid.frames == [CGRect(x: 0, y: 0, width: 158, height: 142)])
        #expect(grid.size == CGSize(width: 328, height: 142))
    }

    @Test("tiles of a row get the tallest one's height; rows are spaced, the last odd tile is alone")
    func rows() {
        let grid = TileGridGeometry(width: 328, spacing: 12, tileHeights: [142, 152, 142])
        #expect(grid.frames == [
            CGRect(x: 0, y: 0, width: 158, height: 152),
            CGRect(x: 170, y: 0, width: 158, height: 152),
            CGRect(x: 0, y: 164, width: 158, height: 142),
        ])
        // The reported size covers every frame: nothing sticks out of the List cell.
        #expect(grid.size == CGSize(width: 328, height: 306))
        #expect(grid.frames.allSatisfy { $0.maxY <= grid.size.height && $0.maxX <= grid.size.width })
    }

    @Test("four tiles: two full rows")
    func fourTiles() {
        let grid = TileGridGeometry(width: 328, spacing: 12, tileHeights: [153, 140, 120, 153])
        #expect(grid.frames.map(\.minY) == [0, 0, 165, 165])
        #expect(grid.frames.map(\.height) == [153, 153, 153, 153])
        #expect(grid.size.height == 318)
    }
}

@Suite("Selected list outline (BUG-34, BUG-42)", .tags(.home))
struct SelectionOutlineTests {
    @Test("the line is inset from the card's edge and its corners are concentric with the card's")
    func concentric() {
        #expect(SelectionOutline.inset > SelectionOutline.lineWidth / 2)
        #expect(SelectionOutline.cornerRadius(inCard: 26) == 26 - SelectionOutline.inset)
        // A square corner (a middle row) stays square.
        #expect(SelectionOutline.cornerRadius(inCard: 0) == 0)
    }
}
