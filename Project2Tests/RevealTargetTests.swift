//
//  RevealTargetTests.swift
//  Project2Tests
//
//  Spec 16 §6: what the list screen changes before it scrolls to a search result
//  (SR-20, SR-27), and the one-shot request in AppNavigation (SR-20, SR-29).
//

import Foundation
import Testing
@testable import Project2

@Suite("Reveal plan", .tags(.search))
struct RevealPlanTests {
    let groupA = UUID(), groupB = UUID()
    let milk = UUID(), bread = UUID()

    func groups(aExpanded: Bool = true, breadBought: Bool = false) -> [RevealPlan.Group] {
        [RevealPlan.Group(id: groupA, isExpanded: aExpanded, items: [.init(id: milk, isComplete: false)]),
         RevealPlan.Group(id: groupB, isExpanded: true, items: [.init(id: bread, isComplete: breadBought)])]
    }

    func request(_ target: RevealTarget, opensItem: Bool = false) -> RevealRequest {
        RevealRequest(listID: UUID(), target: target, opensItem: opensItem)
    }

    @Test("SR-20 an item in an open group: just scroll and highlight")
    func plainItem() {
        let plan = RevealPlan.make(for: request(.item(milk)), groups: groups(), showsCompleted: false, isCovered: false)
        #expect(plan == RevealPlan(target: .item(milk)))
    }

    @Test("SR-20 an item in a collapsed group: the group is expanded first")
    func collapsedGroup() {
        let plan = RevealPlan.make(for: request(.item(milk)), groups: groups(aExpanded: false),
                                   showsCompleted: false, isCovered: false)
        #expect(plan?.expandGroup == groupA)
    }

    @Test("SR-20 a bought item while bought items are hidden: Show Completed turns on")
    func boughtHidden() {
        let hidden = RevealPlan.make(for: request(.item(bread)), groups: groups(breadBought: true),
                                     showsCompleted: false, isCovered: false)
        #expect(hidden?.showCompleted == true)
        let shown = RevealPlan.make(for: request(.item(bread)), groups: groups(breadBought: true),
                                    showsCompleted: true, isCovered: false)
        #expect(shown?.showCompleted == false)
    }

    @Test("SR-21 a group: expanded if collapsed, never Show Completed")
    func group() {
        let plan = RevealPlan.make(for: request(.group(groupA)), groups: groups(aExpanded: false),
                                   showsCompleted: false, isCovered: false)
        #expect(plan == RevealPlan(expandGroup: groupA, target: .group(groupA)))
    }

    @Test("SR-18 only an item opens its card")
    func opensItem() {
        let item = RevealPlan.make(for: request(.item(milk), opensItem: true), groups: groups(),
                                   showsCompleted: false, isCovered: false)
        #expect(item?.opensItem == true)
        let group = RevealPlan.make(for: request(.group(groupA), opensItem: true), groups: groups(),
                                    showsCompleted: false, isCovered: false)
        #expect(group?.opensItem == false)
    }

    @Test("SR-27 a deleted target, or a sheet over the list: no reveal")
    func dropped() {
        #expect(RevealPlan.make(for: request(.item(UUID())), groups: groups(), showsCompleted: false, isCovered: false) == nil)
        #expect(RevealPlan.make(for: request(.group(UUID())), groups: groups(), showsCompleted: false, isCovered: false) == nil)
        #expect(RevealPlan.make(for: request(.item(milk)), groups: groups(), showsCompleted: false, isCovered: true) == nil)
    }

    @Test("SR-23 search keeps the tint 2 s, the purchase bar 1 s; more with Increase Contrast")
    func highlightStyle() {
        #expect(RowHighlightStyle.searchDuration == .seconds(2))
        #expect(RowHighlightStyle.purchaseBarDuration == .seconds(1))
        #expect(RowHighlightStyle.opacity(increasedContrast: true) > RowHighlightStyle.opacity(increasedContrast: false))
    }
}

@MainActor
@Suite("Reveal request", .tags(.search, .navigation))
struct RevealRequestTests {
    @Test("SR-20 reveal opens the list; its screen takes the request once")
    func takenOnce() {
        let navigation = AppNavigation()
        let list = UUID(), item = UUID()
        navigation.reveal(.item(item), inList: list)
        #expect(navigation.selectedListID == list)
        #expect(navigation.takeReveal(for: UUID()) == nil, "another list's screen")
        #expect(navigation.takeReveal(for: list)?.target == .item(item))
        #expect(navigation.takeReveal(for: list) == nil)
    }

    @Test("SR-23 the same result tapped again is a new request")
    func repeatedTap() {
        let navigation = AppNavigation()
        let list = UUID(), group = UUID()
        navigation.reveal(.group(group), inList: list)
        let first = navigation.requestedReveal
        navigation.reveal(.group(group), inList: list)
        #expect(navigation.requestedReveal != first)
    }

    @Test("Leaving the list before its screen took the request drops it")
    func leaving() {
        let navigation = AppNavigation()
        navigation.reveal(.item(UUID()), inList: UUID())
        navigation.selectedListID = nil
        #expect(navigation.requestedReveal == nil)
    }
}
