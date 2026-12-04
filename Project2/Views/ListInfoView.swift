//
//  ListInfoView.swift
//  Project2
//
//  List Info (spec 03, UX_REVIEW §13C): create or edit a list. The form itself is
//  `ListInfoForm`, shared with the Share Extension (spec 14 SE-43); this view connects it
//  to the app: ✓ creates or updates the list in the store, Delete goes through
//  `AppNavigation` once the sheet is gone (LI-10, DM-18).
//
//  The form edits a `ListDraft` (a value copy), so ✕ discards everything
//  (LI-02) and a new list is inserted only on ✓ (LI-01).
//

import SwiftUI

struct ListInfoView: View {
    enum Mode {
        case create(ListDraft)
        case edit(ListModel)
    }

    let mode: Mode

    @Environment(PlannerStore.self) private var store
    @Environment(AppNavigation.self) private var navigation
    /// Set when the user confirmed deletion; the list is deleted after the sheet is gone (LI-10).
    @State private var isPendingDeletion = false

    var body: some View {
        form
            .onDisappear {
                // DM-18: the sheet is gone; if the list is open in the detail, that closes first.
                if isPendingDeletion, case .edit(let list) = mode {
                    isPendingDeletion = false
                    navigation.requestDeletion(of: list, using: store)
                }
            }
    }

    @ViewBuilder
    private var form: some View {
        switch mode {
        case .create(let draft):
            ListInfoForm(draft: draft, isNew: true) { store.createList(from: $0) }
        case .edit(let list):
            // An archived list is not on Home, so it can't be pinned (spec 10). A new list has
            // no items yet, so only an existing one can have priced items (LI-21).
            ListInfoForm(draft: ListDraft(list: list), isNew: false, canPin: !list.isArchived,
                         hasPricedItems: list.hasPricedItems,
                         onDelete: { isPendingDeletion = true }) { draft in
                store.updateList(list, with: draft)
            }
        }
    }
}

#Preview("New") {
    ListInfoView(mode: .create(ListDraft(currencyCode: "EUR")))
        .sampleDataEnvironment()
}

#Preview("Edit") {
    ListInfoView(mode: .edit(SampleData.shared.evaList))
        .sampleDataEnvironment()
}
