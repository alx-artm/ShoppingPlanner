//
//  HomeHapticsTests.swift
//  Project2Tests
//
//  Spec 14 §3: the pinned tile's long-press haptic. HM-54 pins the chosen feedback, so a
//  change to it is deliberate. The `-HMTileHapticVariant` tests cover the Debug-only switch
//  used for the device comparison (§3.3) and go away with it.
//

import SwiftUI
import Testing
@testable import Project2

@Suite("Home haptics", .tags(.home))
struct HomeHapticsTests {
    @Test("The tile menu plays the chosen feedback (HM-54)")
    func tileMenuIsTheChosenFeedback() {
        #expect(HomeHaptics.tileMenu == .impact)
    }

    @Test("Without the argument, the chosen feedback plays")
    func noArgument() {
        #expect(HomeHaptics.tileMenu(arguments: ["Project2"]) == HomeHaptics.tileMenu)
    }

    @Test("Each variant 0…4 selects its candidate of §3.2",
          arguments: zip(0...4, [SensoryFeedback.impact,
                                 .impact(weight: .medium, intensity: 1.0),
                                 .impact(weight: .heavy, intensity: 0.8),
                                 .impact(flexibility: .rigid, intensity: 1.0),
                                 .impact(flexibility: .solid, intensity: 1.0)]))
    func variant(index: Int, expected: SensoryFeedback) {
        let arguments = ["Project2", HomeHaptics.variantArgument, String(index)]
        #expect(HomeHaptics.tileMenu(arguments: arguments) == expected)
    }

    @Test("A missing, non-numeric or out-of-range value falls back to the chosen feedback",
          arguments: [[HomeHaptics.variantArgument],
                      [HomeHaptics.variantArgument, "heavy"],
                      [HomeHaptics.variantArgument, "5"],
                      [HomeHaptics.variantArgument, "-1"]])
    func invalidValue(arguments: [String]) {
        #expect(HomeHaptics.tileMenu(arguments: arguments) == HomeHaptics.tileMenu)
    }
}
