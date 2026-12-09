//
//  SearchCheckOff.swift
//  Project2
//
//  S-3 (spec 16 §7a): ticking items off right in Home search results. The rules live here, so
//  they are unit-tested: which results can be ticked (SR-70, SR-78), the one store call both
//  the list and the results use (SR-71), and the VoiceOver texts shared with the list's
//  checkbox (SR-76).
//

import Foundation

enum SearchCheckOff {
    /// SR-70, SR-78 (D-13 = C): an item result of an active list has a checkbox; one of an
    /// archived list has none. Its bought state shows by the style only, and it is changed in
    /// the list, under the Archived banner (AR-16).
    static func canToggle(_ hit: SearchResults.ItemHit) -> Bool {
        !hit.list.isArchived
    }

    /// SR-71: flips the result's item through `PlannerStore.toggleComplete`, the same call as the
    /// list's checkbox (it also sets / clears `completedAt`, DM-16, and reports a failed save,
    /// DM-17). `false` when the result can't be ticked or its item is gone (SR-15).
    @MainActor
    @discardableResult
    static func toggle(_ hit: SearchResults.ItemHit, using store: PlannerStore) -> Bool {
        guard canToggle(hit), let item = store.item(withID: hit.id) else { return false }
        store.toggleComplete(item)
        // SR-80: a "list became fully bought" event for the review prompt (D-12) must come from
        // `PlannerStore.toggleComplete`, the path this and the list's checkbox share, so a tick
        // from search counts the same. The prompt itself waits until the search ends (Cancel or
        // leaving Home, see `HomeView`), never while the keyboard is up.
        return true
    }
}

/// The checkbox's VoiceOver texts, for the list row and the search result alike (SR-76).
enum ItemCheckText {
    /// The checkbox's value: "Bought" / "Not bought" (LD-07e).
    static func value(isComplete: Bool, locale: Locale = .autoupdatingCurrent, bundle: Bundle = .main) -> String {
        isComplete
            ? String(localized: "Bought", bundle: bundle, locale: locale,
                     comment: "VoiceOver value of an item checkbox.")
            : String(localized: "Not bought", bundle: bundle, locale: locale,
                     comment: "VoiceOver value of an item checkbox.")
    }

    /// What a tap does, as the list's swipe says it: "Bought" for an item still to buy, "Not
    /// Bought" for a bought one. The search result's custom action and menu item (SR-76, SR-79).
    static func toggleActionName(isComplete: Bool, locale: Locale = .autoupdatingCurrent,
                                 bundle: Bundle = .main) -> String {
        isComplete
            ? String(localized: "Not Bought", bundle: bundle, locale: locale,
                     comment: "Swipe action: un-mark a bought item.")
            : String(localized: "Bought", bundle: bundle, locale: locale,
                     comment: "VoiceOver value of an item checkbox.")
    }

    /// The symbol next to `toggleActionName`, the same as the list's swipe.
    static func toggleActionSymbol(isComplete: Bool) -> String {
        isComplete ? "arrow.uturn.backward" : "checkmark"
    }
}
