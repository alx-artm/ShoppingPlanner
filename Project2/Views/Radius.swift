//
//  Radius.swift
//  Project2
//
//  Corner radii shared by our own cards (visual polish audit VP-08).
//

import CoreGraphics

enum Radius {
    /// A card on a grouped background: the radius iOS 26 gives an insetGrouped List section
    /// (`UICollectionViewListCell.cornerConfiguration`, measured on iOS 26.5 and 27.2: 26 pt,
    /// continuous). Pinned tiles use it, so they match the "All Lists" and Archive cards.
    static let card: CGFloat = 26
}

/// The selected list's outline on the iPad sidebar, for "All Lists" rows and pinned tiles
/// alike (BUG-34, BUG-42): a 2 pt line whose middle is `inset` in from the card's edge, with
/// its corners concentric with the card's (the card's radius minus the inset). So the line
/// keeps a margin of the card's own fill and never touches an edge that can be clipped.
enum SelectionOutline {
    static let lineWidth: CGFloat = 2
    /// From the card's edge to the middle of the line.
    static let inset: CGFloat = 3

    /// The line's corner radius inside a card with corners of `cardRadius`; square stays square.
    static func cornerRadius(inCard cardRadius: CGFloat) -> CGFloat {
        max(0, cardRadius - inset)
    }
}
