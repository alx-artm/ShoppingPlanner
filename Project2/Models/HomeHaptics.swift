//
//  HomeHaptics.swift
//  Project2
//
//  The haptic a pinned tile plays when its long-press menu opens (spec 02 HM-50…52,
//  spec 14 §3 HM-53…56). The tile is a `Menu` (BUG-27), which plays no haptic itself, so
//  Home plays this one by hand to match the system haptic of the rows' context menu.
//

import UIKit

/// A UIKit impact: style and intensity of `UIImpactFeedbackGenerator`.
struct TileHaptic: Equatable {
    let style: UIImpactFeedbackGenerator.FeedbackStyle
    let intensity: Double
}

enum HomeHaptics {
    /// HM-54: the tile menu's haptic. The owner chose it on an iPhone on 2026-12-03 (spec 14
    /// §3.3, V6) over every `SensoryFeedback`; a unit test pins it, so change the test with it.
    static let tileMenu = TileHaptic(style: .heavy, intensity: 1.0)
}

/// Plays `HomeHaptics.tileMenu`. `prepare()` when the press begins wakes the Taptic Engine up,
/// so the impact at the menu's opening, 0.42 s later, comes on time and at full strength.
/// UIKit generators play nothing when System Haptics are off (HM-51).
@MainActor
final class TileHapticPlayer {
    private let haptic: TileHaptic
    // `init(style:)` is marked "to be deprecated" in favour of `init(style:view:)`, which
    // needs a UIView that SwiftUI does not give here (spec 14 §3, DECISIONS Р-37).
    private let generator: UIImpactFeedbackGenerator

    init(haptic: TileHaptic = HomeHaptics.tileMenu) {
        self.haptic = haptic
        generator = UIImpactFeedbackGenerator(style: haptic.style)
    }

    /// The press on a tile began: the menu may open soon.
    func pressBegan() {
        generator.prepare()
    }

    /// The menu opened: one impact per opening (HM-50).
    func menuOpened() {
        generator.impactOccurred(intensity: haptic.intensity)
    }
}
