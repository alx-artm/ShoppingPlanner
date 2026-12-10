//
//  BulkCheck.swift
//  Project2
//
//  Bulk check-off (spec 17): group ⋯ "Mark All Bought" / "Uncheck All" and list ⋯
//  "Uncheck All". The rules for when a menu offers them (BC-11...BC-13), the undo record
//  (BC-07, BC-08) and the toast / VoiceOver text live here, so they are unit-tested
//  without a screen. The store does the change itself (`PlannerStore.markAllBought`).
//

import Foundation

/// The one state-dependent item of a group's ⋯ (BC-D2 A, BC-11).
enum GroupBulkAction: Equatable, Sendable {
    case markAllBought
    case uncheckAll

    /// `nil` for an empty group (no menu item), `.markAllBought` while at least one item is
    /// not bought, `.uncheckAll` when every item is bought.
    static func `for`(completionStates states: [Bool]) -> GroupBulkAction? {
        guard !states.isEmpty else { return nil }
        return states.contains(false) ? .markAllBought : .uncheckAll
    }

    static func `for`(_ group: GroupModel) -> GroupBulkAction? {
        .for(completionStates: (group.items ?? []).map(\.isComplete))
    }

    /// The menu item and the group header's VoiceOver action (BC-22) say the same.
    var title: String {
        switch self {
        case .markAllBought:
            String(localized: "Mark All Bought",
                   comment: "Bulk action on a shopping list group / list. 'Bought' = purchased.")
        case .uncheckAll:
            BulkCheckText.uncheckAll
        }
    }

    /// The swipe's Bought / Not Bought glyph family (spec 17 §6.1).
    var systemImage: String {
        switch self {
        case .markAllBought: "checkmark.circle"
        case .uncheckAll: "arrow.uturn.backward.circle"
        }
    }

    /// "group.menu.markAllBought" / "group.menu.uncheckAll" for UI tests.
    var identifier: String {
        switch self {
        case .markAllBought: "markAllBought"
        case .uncheckAll: "uncheckAll"
        }
    }
}

/// Which bulk items the list screen's menus show (BC-11...BC-13).
enum BulkCheckMenu {
    /// Group ⋯ (BC-11). Hidden while the list's search filters (it would be unclear which items
    /// it applies to) and during Reorder Items (BC-13).
    static func groupAction(completionStates: [Bool], isFiltering: Bool,
                            isReordering: Bool) -> GroupBulkAction? {
        guard !isFiltering, !isReordering else { return nil }
        return GroupBulkAction.for(completionStates: completionStates)
    }

    static func groupAction(for group: GroupModel, isFiltering: Bool,
                            isReordering: Bool) -> GroupBulkAction? {
        groupAction(completionStates: (group.items ?? []).map(\.isComplete),
                    isFiltering: isFiltering, isReordering: isReordering)
    }

    /// List ⋯ "Uncheck All": only when something is bought (BC-12), and not while filtering or
    /// reordering (BC-13).
    static func showsListUncheckAll(hasBoughtItems: Bool, isFiltering: Bool,
                                    isReordering: Bool) -> Bool {
        hasBoughtItems && !isFiltering && !isReordering
    }

    static func showsListUncheckAll(for list: ListModel, isFiltering: Bool,
                                    isReordering: Bool) -> Bool {
        showsListUncheckAll(hasBoughtItems: list.allItems.contains(where: \.isComplete),
                            isFiltering: isFiltering, isReordering: isReordering)
    }
}

/// What one bulk operation changed (BC-07): only the items it changed, with their previous
/// state, so Undo restores exactly that (BC-08). Held only while its toast is shown, never saved.
struct BulkCheckChange: Identifiable, Equatable {
    enum Kind: Equatable, Sendable {
        case markedBought
        case unchecked
    }

    struct Previous: Equatable, Sendable {
        var isComplete: Bool
        var completedAt: Date?
    }

    /// A new toast for every operation, even one with the same items.
    let id = UUID()
    let kind: Kind
    /// Item `uuid` → its `isComplete` / `completedAt` before the operation.
    let previous: [UUID: Previous]

    var count: Int { previous.count }
    var isEmpty: Bool { previous.isEmpty }

    /// The toast and the VoiceOver announcement (BC-14, BC-15, BC-22).
    var message: String { BulkCheckText.message(kind: kind, count: count) }
}

enum BulkCheckText {
    static var uncheckAll: String {
        String(localized: "Uncheck All",
               comment: "Bulk action on a shopping list group / list. 'Bought' = purchased.")
    }

    /// "5 items marked bought" / "5 items unchecked" (plural variants in the catalog, BC-23).
    static func message(kind: BulkCheckChange.Kind, count: Int) -> String {
        switch kind {
        case .markedBought:
            String(localized: "\(count) items marked bought",
                   comment: "Toast and VoiceOver after a bulk action on a shopping list group / list. 'Bought' = purchased.")
        case .unchecked:
            String(localized: "\(count) items unchecked",
                   comment: "Toast and VoiceOver after a bulk action on a shopping list group / list. 'Bought' = purchased.")
        }
    }
}
