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
/// so the impact at the menu's opening, ~0.2 s later, comes on time and at full strength.
/// UIKit generators play nothing when System Haptics are off (HM-51).
///
/// One generator for the app, made on the first press. It is not view state: a view's `init`
/// never builds one, and a launch without a press (the unit-test host) never creates it. The
/// press start comes from the tile's button style, not from a gesture, so nothing competes
/// with the `Menu`'s own tap (`TileButtonStyle` in HomeView.swift).
@MainActor
enum TileHapticPlayer {
    private static var generator: UIImpactFeedbackGenerator?

    // `init(style:)` is marked "to be deprecated" in favour of `init(style:view:)`, which
    // needs a UIView that SwiftUI does not give here (spec 14 §3, DECISIONS Р-37).
    private static var tileGenerator: UIImpactFeedbackGenerator {
        if let generator { return generator }
        let created = UIImpactFeedbackGenerator(style: HomeHaptics.tileMenu.style)
        generator = created
        return created
    }

    /// The press on a tile began: the menu may open soon.
    static func pressBegan() {
        tileGenerator.prepare()
    }

    /// The menu opened: one impact per opening (HM-50).
    static func menuOpened() {
        tileGenerator.impactOccurred(intensity: HomeHaptics.tileMenu.intensity)
    }
}
