//
//  HomeTileLayoutTests.swift
//  Project2Tests
//
//  VP-01 (visual polish audit, spec 02 HM-28): a pinned tile shows a long name on up to two
//  lines. Two tiles sit in a `Grid` row like on Home, with the amounts of the Russian App Store
//  demo (a wide "478 000 ₽" next to the long name), and the row is measured at every width
//  from an iPhone SE to a 6.9" iPhone: a name that doesn't fit one line must make the row one
//  name line taller than a short name does.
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
        let grid = Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                ListTileView(list: first)
                ListTileView(list: second)
            }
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
}
