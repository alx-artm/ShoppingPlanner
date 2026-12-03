//
//  GroupNameAlert.swift
//  Project2
//
//  The New Group / Rename Group alert with a name field (LD-01). One component for the list
//  screen and the Share Extension's composer (spec 14 SE-50, §7), so both show the same
//  catalog strings. Shared with the extension by target membership; it must not read
//  `AppNavigation` or other app-only environment values.
//

import SwiftUI

/// New Group or Rename: the same alert with a text field.
enum GroupNameAlert {
    case new
    case rename(GroupModel)

    var isNew: Bool {
        if case .new = self { true } else { false }
    }

    var title: Text {
        switch self {
        case .new: Text("New Group")
        case .rename: Text("Rename Group")
        }
    }
}

extension View {
    /// Shows the alert while `alert` is set. Add / Save is off for a blank name (after trimming);
    /// `onCommit` gets the alert that was shown, Cancel just closes it.
    func groupNameAlert(_ alert: Binding<GroupNameAlert?>, name: Binding<String>,
                        onCommit: @escaping (GroupNameAlert) -> Void) -> some View {
        self.alert(alert.wrappedValue?.title ?? Text(verbatim: ""), isPresented: Binding(
            get: { alert.wrappedValue != nil },
            set: { if !$0 { alert.wrappedValue = nil } }
        ), presenting: alert.wrappedValue) { shown in
            TextField("Group name", text: name)
                .accessibilityIdentifier("groupName.field")
            Button("Cancel", role: .cancel) {}
            Button(shown.isNew ? "Add" : "Save") { onCommit(shown) }
                .disabled(PlannerStore.normalizedName(name.wrappedValue) == nil)
                .accessibilityIdentifier("groupName.saveButton")
        }
    }
}
