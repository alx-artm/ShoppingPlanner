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
        #expect(HomeHaptics.tileMenu == .sensory(.impact))
    }

    @Test("Without the argument, the chosen feedback plays")
    func noArgument() {
        #expect(HomeHaptics.tileMenu(arguments: ["Project2"]) == HomeHaptics.tileMenu)
    }

    @Test("Each variant 0…8 selects its candidate (§3.2 and the UIKit generators)",
          arguments: zip(0...8, [TileHaptic.sensory(.impact),
                                 .sensory(.impact(weight: .medium, intensity: 1.0)),
                                 .sensory(.impact(weight: .heavy, intensity: 0.8)),
                                 .sensory(.impact(flexibility: .rigid, intensity: 1.0)),
                                 .sensory(.impact(flexibility: .solid, intensity: 1.0)),
                                 .impactGenerator(.medium, intensity: 1.0, prepares: true),
                                 .impactGenerator(.heavy, intensity: 1.0, prepares: true),
                                 .impactGenerator(.rigid, intensity: 1.0, prepares: true),
                                 .impactGenerator(.medium, intensity: 1.0, prepares: false)]))
    func variant(index: Int, expected: TileHaptic) {
        let arguments = ["Project2", HomeHaptics.variantArgument, String(index)]
        #expect(HomeHaptics.tileMenu(arguments: arguments) == expected)
    }

    @Test("Only a SensoryFeedback candidate plays through .sensoryFeedback")
    func sensoryFeedbackOnlyForSensoryCandidates() {
        #expect(TileHaptic.sensory(.impact).sensoryFeedback == .impact)
        #expect(TileHaptic.impactGenerator(.rigid, intensity: 1.0, prepares: true).sensoryFeedback == nil)
    }

    @Test("A missing, non-numeric or out-of-range value falls back to the chosen feedback",
          arguments: [[HomeHaptics.variantArgument],
                      [HomeHaptics.variantArgument, "heavy"],
                      [HomeHaptics.variantArgument, "9"],
                      [HomeHaptics.variantArgument, "-1"]])
    func invalidValue(arguments: [String]) {
        #expect(HomeHaptics.tileMenu(arguments: arguments) == HomeHaptics.tileMenu)
    }
}
