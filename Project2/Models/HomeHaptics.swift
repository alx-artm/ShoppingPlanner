//
//  HomeHaptics.swift
//  Project2
//
//  The haptic a pinned tile plays when its long-press menu opens (spec 02 HM-50…52,
//  spec 14 §3 HM-53…56). The tile is a `Menu` (BUG-27), which plays no haptic itself, so
//  Home plays this one by hand to match the system haptic of the rows' context menu.
//

import SwiftUI
import UIKit

/// One way to play the tile menu's haptic: a SwiftUI `SensoryFeedback`, or a UIKit impact
/// generator that can be warmed up with `prepare()` when the press begins.
enum TileHaptic: Equatable {
    case sensory(SensoryFeedback)
    case impactGenerator(UIImpactFeedbackGenerator.FeedbackStyle, intensity: Double, prepares: Bool)

    /// What `.sensoryFeedback` plays; `nil` when a UIKit generator plays instead.
    var sensoryFeedback: SensoryFeedback? {
        if case .sensory(let feedback) = self { feedback } else { nil }
    }
}

enum HomeHaptics {
    /// HM-54: the tile menu's haptic. Chosen on a device with the protocol of spec 14 §3.3;
    /// a unit test pins it, so change the test together with it.
    static let tileMenu: TileHaptic = .sensory(.impact)

    /// What Home plays: `tileMenu`, or in a Debug build the candidate picked with
    /// `-HMTileHapticVariant <0…8>`.
    static var current: TileHaptic {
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

    /// The candidates V0…V4 of spec 14 §3.2 and the UIKit ones V5…V8, by index.
    static let candidates: [TileHaptic] = [
        .sensory(.impact),                                      // V0: the 1.0 haptic (control)
        .sensory(.impact(weight: .medium, intensity: 1.0)),     // V1
        .sensory(.impact(weight: .heavy, intensity: 0.8)),      // V2
        .sensory(.impact(flexibility: .rigid, intensity: 1.0)), // V3
        .sensory(.impact(flexibility: .solid, intensity: 1.0)), // V4
        .impactGenerator(.medium, intensity: 1.0, prepares: true),  // V5
        .impactGenerator(.heavy, intensity: 1.0, prepares: true),   // V6
        .impactGenerator(.rigid, intensity: 1.0, prepares: true),   // V7
        .impactGenerator(.medium, intensity: 1.0, prepares: false), // V8: V5 without prepare()
    ]

    /// The candidate after `variantArgument`, or `tileMenu` without one or with a value
    /// outside 0…8.
    static func tileMenu(arguments: [String]) -> TileHaptic {
        guard let index = arguments.firstIndex(of: variantArgument),
              arguments.indices.contains(index + 1),
              let variant = Int(arguments[index + 1]),
              candidates.indices.contains(variant) else { return tileMenu }
        return candidates[variant]
    }
    #endif
}

/// Plays a `TileHaptic.impactGenerator`: warms the Taptic Engine up when the press begins,
/// so the impact at the menu's opening comes on time and at full strength.
@MainActor
final class TileHapticPlayer {
    private var generator: UIImpactFeedbackGenerator?

    /// The press on a tile began: the menu may open in 0.42 s.
    func pressBegan(_ haptic: TileHaptic) {
        guard case .impactGenerator(let style, _, true) = haptic else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        self.generator = generator
    }

    /// The menu opened: plays the impact, with the generator prepared at the press if any.
    func menuOpened(_ haptic: TileHaptic) {
        guard case .impactGenerator(let style, let intensity, _) = haptic else { return }
        let generator = self.generator ?? UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred(intensity: intensity)
        self.generator = nil
    }
}
