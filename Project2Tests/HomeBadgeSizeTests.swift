//
//  HomeBadgeSizeTests.swift
//  Project2Tests
//
//  Spec 02 HM-47 / HM-48: the list badge has one diameter on Home, on a pinned tile and in
//  an "All Lists" row, at any text size: 32 pt at Large, scaled like `.body`. Both views draw
//  `HomeListIconBadge`, so measuring that view checks the size the two of them show.
//

import SwiftUI
import Testing
import UIKit
@testable import Project2

@MainActor
@Suite("Home list badge size", .tags(.home))
struct HomeBadgeSizeTests {

    /// The size SwiftUI gives `HomeListIconBadge` at `size`.
    private func measuredDiameter(at size: DynamicTypeSize) -> CGSize {
        let list = ListModel(name: "Kitchen", iconName: "cart", color: .orange)
        let host = UIHostingController(rootView: HomeListIconBadge(list: list).environment(\.dynamicTypeSize, size))
        return host.sizeThatFits(in: CGSize(width: 1_000, height: 1_000))
    }

    @Test("HM-47 32 pt at the default text size")
    func defaultSize() {
        let size = measuredDiameter(at: .large)
        #expect(abs(size.width - 32) <= 0.5)
        #expect(abs(size.height - 32) <= 0.5)
    }

    @Test("HM-47 scales like .body at accessibility sizes", arguments: [DynamicTypeSize.xxxLarge, .accessibility3])
    func scalesLikeBody(_ dynamicTypeSize: DynamicTypeSize) {
        let category = UIContentSizeCategory(dynamicTypeSize)
        let expected = UIFontMetrics(forTextStyle: .body)
            .scaledValue(for: HomeListIconBadge.baseDiameter,
                         compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
        let size = measuredDiameter(at: dynamicTypeSize)
        #expect(expected > 32)
        #expect(abs(size.width - expected) <= 0.5, "\(size.width) vs \(expected)")
    }

    @Test("HM-48 one definition: 32 pt relative to .body")
    func oneDefinition() {
        #expect(HomeListIconBadge.baseDiameter == 32)
        #expect(HomeListIconBadge.textStyle == .body)
    }
}
