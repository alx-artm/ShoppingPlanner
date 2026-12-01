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
