//
//  LinkCardMetrics.swift
//  Project2
//
//  Sizes of the link picture, shared by item details and the Share composer (VP-09), so
//  it is in the app and the Share extension target.
//

import CoreGraphics

/// Sizes of the link card (spec 06 A.2).
enum LinkCardMetrics {
    /// og:image proportions: the picture is 1.91 times wider than high.
    static let heroAspectRatio: CGFloat = 1.91
    /// The picture is never higher than this, also in a wide iPad form sheet.
    static let heroMaxHeight: CGFloat = 180
    /// Corner radius of the picture.
    static let heroCornerRadius: CGFloat = 12
    /// The square tile with the link symbol of a preview without a picture.
    static let tileSide: CGFloat = 64
    static let tileCornerRadius: CGFloat = 10

    /// Height of the picture for a card `width` points wide.
    static func heroHeight(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return min(width / heroAspectRatio, heroMaxHeight)
    }
}
