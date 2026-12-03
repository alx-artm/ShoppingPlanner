//
//  HomeHaptics.swift
//  Project2
//
//  The haptic a pinned tile plays when its long-press menu opens (spec 02 HM-50…52,
//  spec 14 §3 HM-53…56). The tile is a `Menu` (BUG-27), which plays no haptic itself, so
//  Home plays this one by hand to match the system haptic of the rows' context menu.
//

import SwiftUI

enum HomeHaptics {
    /// HM-54: the tile menu's haptic. Chosen on a device with the protocol of spec 14 §3.3;
    /// a unit test pins it, so change the test together with it.
    static let tileMenu: SensoryFeedback = .impact

    /// What Home plays: `tileMenu`, or in a Debug build the candidate picked with
    /// `-HMTileHapticVariant <0…4>`.
    static var current: SensoryFeedback {
        #if DEBUG
        tileMenu(arguments: ProcessInfo.processInfo.arguments)
        #else
        tileMenu
        #endif
    }

    #if DEBUG
    // Debug only, and only while the owner compares the candidates on an iPhone (spec 14 §3.3,
    // the Simulator plays no haptics). Remove before merging; Release never has it (HM-56).

    /// Xcode → Edit Scheme → Run → Arguments: `-HMTileHapticVariant 2`.
    static let variantArgument = "-HMTileHapticVariant"

    /// The candidates V0…V4 of spec 14 §3.2, by index.
    static let candidates: [SensoryFeedback] = [
        .impact,                                     // V0: the 1.0 haptic (control)
        .impact(weight: .medium, intensity: 1.0),    // V1
        .impact(weight: .heavy, intensity: 0.8),     // V2
        .impact(flexibility: .rigid, intensity: 1.0), // V3
        .impact(flexibility: .solid, intensity: 1.0), // V4
    ]

    /// The candidate after `variantArgument`, or `tileMenu` without one or with a value
    /// outside 0…4.
    static func tileMenu(arguments: [String]) -> SensoryFeedback {
        guard let index = arguments.firstIndex(of: variantArgument),
              arguments.indices.contains(index + 1),
              let variant = Int(arguments[index + 1]),
              candidates.indices.contains(variant) else { return tileMenu }
        return candidates[variant]
    }
    #endif
}
