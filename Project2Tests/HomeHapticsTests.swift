//
//  HomeHapticsTests.swift
//  Project2Tests
//
//  Spec 14 §3: the pinned tile's long-press haptic. HM-54 pins the feedback the owner chose
//  on a device (V6), so a change to it is deliberate.
//

import Testing
import UIKit
@testable import Project2

@Suite("Home haptics", .tags(.home))
struct HomeHapticsTests {
    @Test("The tile menu plays the chosen feedback: heavy impact at full intensity (HM-54)")
    func tileMenuIsTheChosenFeedback() {
        #expect(HomeHaptics.tileMenu == TileHaptic(style: .heavy, intensity: 1.0))
    }
}
