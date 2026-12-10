//
//  RevealTarget.swift
//  Project2
//
//  Jumping from a Home search result into its list (spec 16 §6, SR-20…SR-29): what to reveal,
//  and what the list screen must change before it scrolls there. Pure values, unit-tested.
//
//  The request lives in `AppNavigation` (not in the list screen's `@State`): the list screen
//  is built anew for each list (`.id(list.uuid)`), and on iPad it may already be on screen.
//

import Foundation

/// What a search result points at inside its list.
enum RevealTarget: Equatable, Hashable, Sendable {
    case group(UUID)
    case item(UUID)
}

/// One tap on a result: the list to open and what to show in it. A new tap is a new request,
/// even for the same target (`token`), so the highlight starts again (SR-23).
struct RevealRequest: Equatable, Sendable {
    let listID: UUID
    let target: RevealTarget
    /// "Edit Item…" in the result's menu: after the reveal, the item card opens (SR-18, D-1 A+).
    let opensItem: Bool
    let token = UUID()
}

/// What the list screen does for a reveal (SR-20).
struct RevealPlan: Equatable, Sendable {
    /// Expand this group first (it was collapsed; persisted, as LD-27 does).
    var expandGroup: UUID?
    /// Turn on "Show Completed": the item is bought and bought items are hidden (persisted).
    var showCompleted = false
    /// Scroll to this and highlight it.
    var target: RevealTarget
    /// Open the item card after the scroll (only for an item, only from "Edit Item…").
    var opensItem = false
    /// The list's own search hides the target: it is cleared first (SR-20, S-2).
    var clearsSearch = false

    /// A group of the open list, as the plan needs it.
    struct Group: Equatable, Sendable {
        let id: UUID
        let isExpanded: Bool
        let items: [Item]
    }

    struct Item: Equatable, Sendable {
        let id: UUID
        let isComplete: Bool
    }

    /// SR-20, SR-27. `nil` (the list opens, nothing scrolls) when the target is no longer in
    /// this list (deleted, or moved away by sync meanwhile), or when a sheet or a dialog covers
    /// the list (`isCovered`): the reveal is dropped, never shown later (as HT-13).
    /// `filter`: the list's own search, when one is active (S-2).
    static func make(for request: RevealRequest, groups: [Group], showsCompleted: Bool,
                     isCovered: Bool, filter: ListFilter? = nil) -> RevealPlan? {
        guard !isCovered else { return nil }
        let clearsSearch = filter?.hides(request.target) ?? false
        switch request.target {
        case .group(let id):
            guard let group = groups.first(where: { $0.id == id }) else { return nil }
            return RevealPlan(expandGroup: group.isExpanded ? nil : id, target: request.target,
                              clearsSearch: clearsSearch)
        case .item(let id):
            for group in groups {
                guard let item = group.items.first(where: { $0.id == id }) else { continue }
                return RevealPlan(expandGroup: group.isExpanded ? nil : group.id,
                                  showCompleted: item.isComplete && !showsCompleted,
                                  target: request.target,
                                  opensItem: request.opensItem,
                                  clearsSearch: clearsSearch)
            }
            return nil
        }
    }
}

/// How long a revealed row stays tinted (SR-23, LD-27), and how strongly.
enum RowHighlightStyle {
    /// After a purchase bar tap: the user is already looking at the list.
    static let purchaseBarDuration: Duration = .seconds(1)
    /// After a jump from search: the push takes ~0.4 s, so 1 s would be missed.
    static let searchDuration: Duration = .seconds(2)
    /// The tint fades out over this time.
    static let fadeOut = 0.3
    /// After a jump from search: VoiceOver focus (and "Edit Item…"'s card) wait this long, so
    /// the push and the scroll have settled first (SR-24).
    static let settleDelay: Duration = .milliseconds(700)
    /// The list's color at this opacity; more with Increase Contrast.
    static func opacity(increasedContrast: Bool) -> Double {
        increasedContrast ? 0.3 : 0.2
    }
}
