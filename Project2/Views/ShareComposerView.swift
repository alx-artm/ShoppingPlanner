//
//  ShareComposerView.swift
//  Project2
//
//  The Share Extension's screens (spec 06 B.2): the compose form, "This link can't be
//  added", "No link found" (SE-34) and "isn't available right now". Shown by `ShareViewController` in the extension
//  and, for UI tests, in a sheet of the app (`-UITestsShareComposer`, B.5).
//

import SwiftUI

/// What the extension shows.
enum ShareScreen {
    case compose(ShareComposerModel)
    case unsupported
    /// Only text without a link (SE-34).
    case noLink
    case unavailable
}

struct ShareRootView: View {
    let screen: ShareScreen
    /// The item was saved: close (and, in the extension, signal the app).
    let onSave: () -> Void
    /// Cancel, Close, or swipe down: nothing was written.
    let onCancel: () -> Void

    var body: some View {
        content
            // Plum (B.4 p.9): the extension's remote view doesn't pick up the global accent
            // color by itself, so Save was system blue in Safari's share sheet.
            .tint(Color("AccentColor"))
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case .compose(let model):
            ShareComposerView(model: model, onSave: onSave, onCancel: onCancel)
        case .unsupported:
            ShareMessageView(
                title: "This link can't be added",
                message: "Share a web page link, like a product page in Safari.",
                systemImage: "link.badge.plus",
                identifier: "share.unsupported",
                onClose: onCancel)
        case .noLink:
            ShareMessageView(
                title: "No link found",
                message: "Sumwise saves product links — share a product page.",
                systemImage: "link",
                identifier: "share.noLink",
                onClose: onCancel)
        case .unavailable:
            ShareMessageView(
                title: "Sumwise isn't available right now",
                message: "Open the app and try again.",
                systemImage: "exclamationmark.triangle",
                identifier: "share.unavailable",
                onClose: onCancel)
        }
    }
}

struct ShareComposerView: View {
    @Bindable var model: ShareComposerModel
    let onSave: () -> Void
    let onCancel: () -> Void

    private enum Field: Hashable { case name, newList, price }
    @FocusState private var focus: Field?
    @Environment(\.locale) private var locale
    /// The New Group alert of the Group row (SE-51) and the name typed in it.
    @State private var groupAlert: GroupNameAlert?
    @State private var groupName = ""
    /// The List Info form of "New List" mode (SE-43).
    @State private var isEditingListInfo = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        ShareLinkCard(title: model.pageTitle, host: model.payload.host, image: model.cardImage)
                    } footer: {
                        // SE-60 (D7 = Z-C): the app sent only the link and no title came. Text only:
                        // an extension can't open Safari.
                        if model.dataNote == .openInSafari {
                            Label {
                                Text("Couldn't load details from the app. For the name, picture and price, open this page in Safari and share it from there.",
                                     comment: "Share Extension: under the link card when another app sent only a link and the page's title couldn't be loaded.")
                                    .accessibilityIdentifier("share.openInSafariHint")
                            } icon: {
                                Image(systemName: "safari")
                            }
                        }
                    }
                    Section("Name") {
                        TextField("Item name", text: Binding(get: { model.name }, set: { model.editName($0) }),
                                  axis: .vertical)
                            .focused($focus, equals: .name)
                            .accessibilityIdentifier("share.nameField")
                    }
                    Section {
                        destinationRows
                    } footer: {
                        // SE-15: a hint only; saving a second one is allowed.
                        if let group = model.duplicateGroupName {
                            Label {
                                Text("Already in this list · \(group)",
                                     comment: "Share Extension: the selected list already has an item with this link; the group's name.")
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                            .accessibilityIdentifier("share.duplicateHint")
                        }
                    }
                    Section {
                        priceRow
                        Toggle(isOn: $model.isMustHave) {
                            Label("Must-Have", systemImage: "star.fill")
                        }
                        // Orange like the ★ of the row (M7.5): the switch, and the icon (a Form
                        // tints row icons with the accent unless `listItemTint` says otherwise).
                        .tint(.orange)
                        .listItemTint(.orange)
                        .accessibilityIdentifier("share.mustHaveToggle")
                    }
                    if let error = model.saveError {
                        Section {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("share.saveError")
                        }
                    }
                }
                // The error appears while typing: bring the whole row (field + "Not a price")
                // above the keyboard, not only the text field (PR 1 review note).
                .onChange(of: model.hasPriceError) { _, hasError in
                    guard hasError, focus == .price else { return }
                    withAnimation { proxy.scrollTo(Field.price, anchor: .bottom) }
                }
            }
            .navigationTitle("Add to List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Glass icon buttons like the app's other sheets: with text buttons the RU title
                // "Добавить в список" was cut off between them (PR 1 review note).
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) {
                        model.cancel()
                        onCancel()
                    }
                    .accessibilityIdentifier("share.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", role: .confirm) {
                        if model.save() != nil { onSave() }
                    }
                    .disabled(!model.canSave)
                    .accessibilityIdentifier("share.saveButton")
                }
            }
            .navigationDestination(for: SharePickerRoute.self) { route in
                switch route {
                case .lists: ShareListPicker(model: model)
                case .groups: ShareGroupPicker(model: model)
                }
            }
        }
        .groupNameAlert($groupAlert, name: $groupName) { _ in model.nameNewGroup(groupName) }
        // SE-43, SE-44: the app's List Info form on a copy of the draft; ✓ hands it back, ✕ drops
        // it. Nothing reaches the store before the composer's Save.
        .sheet(isPresented: $isEditingListInfo) {
            ListInfoForm(draft: model.newListDraft, isNew: true) { model.newListDraft = $0 }
        }
        .task { model.start() }
    }

    // MARK: List and group

    @ViewBuilder
    private var destinationRows: some View {
        if model.lists.isEmpty {
            // SE-05: no active list → the extension creates one. List Info doesn't open by
            // itself here (BUG-39): only an explicit "New List…" does; the row is one tap away.
            newListField
            newListInfoRow
            newGroupRow
        } else {
            NavigationLink(value: SharePickerRoute.lists) {
                LabeledContent("List") {
                    if let list = model.selectedList {
                        ShareListLabel(list: list)
                    } else {
                        Text("New List")
                    }
                }
            }
            .accessibilityIdentifier("share.listPicker")
            if model.selectedList == nil {
                newListField
                newListInfoRow
                newGroupRow
            } else if model.groups.isEmpty {
                newGroupRow
            } else {
                NavigationLink(value: SharePickerRoute.groups) {
                    LabeledContent("Group", value: groupTitle)
                }
                .accessibilityIdentifier("share.groupPicker")
            }
        }
    }

    /// The picked group, or "<name> (new)" for the one Save creates (SE-50).
    private var groupTitle: String {
        if let name = model.groupToCreate {
            String(localized: "\(name) (new)",
                   comment: "Share Extension: the Group row when Save will create this group. The argument is the group's name.")
        } else {
            model.selectedGroup?.name ?? ""
        }
    }

    /// SE-51: a new list, or a list without groups, has no group to pick. A tap names the
    /// group Save creates ("Items" until renamed) in the New Group alert, without a picker.
    private var newGroupRow: some View {
        Button {
            groupName = model.newGroupPrefill
            groupAlert = .new
        } label: {
            // The tinted "Group" says the row is a button (no chevron: no picker opens); the
            // value stays secondary like the other rows.
            LabeledContent {
                Text(verbatim: groupTitle).foregroundStyle(.secondary)
            } label: {
                Text("Group")
            }
        }
        .accessibilityHint(Text("Names the new group",
                                comment: "Share Extension: VoiceOver hint of the Group row when Save will create a new group."))
        .accessibilityIdentifier("share.groupPicker")
    }

    /// SE-41: the new list's icon on its color, currency and budget; a tap opens List Info.
    private var newListInfoRow: some View {
        let draft = model.newListDraft
        return Button {
            isEditingListInfo = true
        } label: {
            // Like the Group row: the tinted label says it's a button; the value stays secondary.
            LabeledContent {
                HStack(spacing: 8) {
                    ListIconBadge(iconName: draft.iconName, iconKind: draft.iconKind,
                                  color: draft.color, diameter: 24)
                    Group {
                        if let budget = ShareComposerModel.budgetText(of: draft, locale: locale) {
                            Text(verbatim: "\(draft.currencyCode) · \(budget)")
                        } else {
                            Text(verbatim: draft.currencyCode)
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            } label: {
                Text("List Info")
            }
        }
        .accessibilityLabel(Text("List Info"))
        .accessibilityValue(Text(verbatim: model.newListInfoSummary))
        .accessibilityIdentifier("share.newListInfo")
    }

    private var newListField: some View {
        LabeledContent("New List Name") {
            // BUG-36: the name a blank list is saved with, as in List Info.
            TextField("New List", text: $model.newListName)
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: .newList)
                .accessibilityIdentifier("share.newListName")
        }
    }

    // MARK: Price

    private var priceRow: some View {
        let affix = CurrencyAffix(currencyCode: model.currencyCode, locale: locale)
        return LabeledContent {
            HStack(spacing: 4) {
                if affix.position == .prefix { symbol(affix) }
                TextField("Price", text: Binding(get: { model.priceText }, set: { model.editPrice($0) }))
                    .keyboardType(affix.fractionDigits == 0 ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 44, alignment: .trailing)
                    .focused($focus, equals: .price)
                    .accessibilityIdentifier("share.priceField")
                if affix.position == .suffix { symbol(affix) }
            }
        } label: {
            Text("Price")
            // In the row itself, not a section footer: the keyboard covered the footer
            // (PR 1 review note).
            if model.hasPriceError {
                Text("Not a price")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("share.priceError")
            } else if let hint = model.pagePriceHint {
                Text(verbatim: hint)
                    .accessibilityIdentifier("share.pagePriceHint")
            } else if model.dataNote == .notFound {
                // SE-57: a note, not an error: secondary like the page price, no icon.
                Text("Price not found on this page — enter it yourself.",
                     comment: "Share Extension: under the price field when Safari sent the page but its price couldn't be read.")
                    .accessibilityIdentifier("share.noPriceHint")
            }
        }
        .id(Field.price)
        // The field hugs its digits; a tap anywhere on the row starts typing.
        .contentShape(.rect)
        .onTapGesture { focus = .price }
    }

    private func symbol(_ affix: CurrencyAffix) -> some View {
        Text(verbatim: affix.symbol)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            .accessibilityIdentifier("share.priceField.symbol")
    }
}

private enum SharePickerRoute: Hashable {
    case lists, groups
}

/// The page: tile, title, host (B.2). The tile shows Safari's og:image once it is loaded (B3),
/// otherwise the `link` symbol, like the row tile (M5.1).
private struct ShareLinkCard: View {
    let title: String?
    let host: String
    let image: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            let shape = RoundedRectangle(cornerRadius: LinkCardMetrics.tileCornerRadius, style: .continuous)
            shape
                .fill(Color(.quaternaryLabel))
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "link")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                }
                .clipShape(shape)
                // Product photos are usually on white: the outline keeps their edge (A.1 p.6).
                .overlay { shape.strokeBorder(Color(.separator), lineWidth: 0.5) }
                .frame(width: LinkCardMetrics.tileSide, height: LinkCardMetrics.tileSide)
            VStack(alignment: .leading, spacing: 2) {
                // Without a page title yet, the host alone (not twice).
                Text(verbatim: title ?? host)
                    .font(.headline)
                    .lineLimit(3)
                if title != nil {
                    Text(verbatim: host)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Link: \(title ?? host), \(host)"))
        // For UI tests: whether the picture is shown (VoiceOver hides it, SE-02b).
        .accessibilityValue(image == nil ? Text(verbatim: "") : Text("Picture"))
        .accessibilityIdentifier("share.linkCard")
    }
}

/// "🏠 Apartment (EUR)" in the List row and the picker.
private struct ShareListLabel: View {
    let list: ListModel

    var body: some View {
        HStack(spacing: 8) {
            ListIconBadge(list: list, diameter: 24)
            Text(verbatim: list.name)
                .foregroundStyle(.primary)
            Text(verbatim: list.currencyCode)
                .foregroundStyle(.secondary)
        }
    }
}

/// Active lists, pinned first, then "New List…" (SE-04a).
private struct ShareListPicker: View {
    @Bindable var model: ShareComposerModel
    @Environment(\.dismiss) private var dismiss
    /// "New List…" opens List Info at once (BUG-39), like "New Group…" opens its alert.
    @State private var isCreatingList = false
    /// ✓ was tapped: the picker closes once the form is gone.
    @State private var didChooseNewList = false

    var body: some View {
        List {
            ForEach(model.lists) { list in
                Button {
                    model.destination = .list(list.uuid)
                    dismiss()
                } label: {
                    HStack {
                        ShareListLabel(list: list)
                        Spacer()
                        if model.destination == .list(list.uuid) {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(model.destination == .list(list.uuid) ? .isSelected : [])
                .accessibilityIdentifier("share.listRow.\(list.name)")
            }
            Button {
                didChooseNewList = false
                isCreatingList = true
            } label: {
                Label("New List…", systemImage: "plus")
            }
            .accessibilityIdentifier("share.newListRow")
        }
        .navigationTitle("List")
        .navigationBarTitleDisplayMode(.inline)
        // BUG-39: ✓ makes the draft the new list and closes the picker after the form; ✕ keeps
        // the picker open and the list as it was (like the New Group alert, SE-50). The form
        // starts from the session's draft (SE-48).
        .sheet(isPresented: $isCreatingList, onDismiss: {
            if didChooseNewList { dismiss() }
        }) {
            ListInfoForm(draft: model.newListDraft, isNew: true) { draft in
                model.chooseNewList(draft)
                didChooseNewList = true
            }
        }
    }
}

/// The selected list's groups in display order (SE-04), then "New Group…" (SE-50).
private struct ShareGroupPicker: View {
    @Bindable var model: ShareComposerModel
    @Environment(\.dismiss) private var dismiss
    @State private var groupAlert: GroupNameAlert?
    @State private var groupName = ""

    var body: some View {
        List {
            ForEach(model.groups) { group in
                Button {
                    model.groupID = group.uuid
                    dismiss()
                } label: {
                    HStack {
                        Text(verbatim: group.name).foregroundStyle(.primary)
                        Spacer()
                        if model.groupID == group.uuid {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(model.groupID == group.uuid ? .isSelected : [])
                .accessibilityIdentifier("share.groupRow.\(group.name)")
            }
            Button {
                groupName = model.newGroupPrefill
                groupAlert = .new
            } label: {
                Label {
                    Text("New Group…", comment: "Share Extension: last row of the group picker, names a new group created on Save.")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .accessibilityIdentifier("share.newGroupRow")
        }
        .navigationTitle("Group")
        .navigationBarTitleDisplayMode(.inline)
        // Add closes the picker; Cancel keeps it open and the group as it was (SE-50).
        .groupNameAlert($groupAlert, name: $groupName) { _ in
            model.nameNewGroup(groupName)
            dismiss()
        }
    }
}

/// "This link can't be added" / "isn't available right now" + Close.
private struct ShareMessageView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let systemImage: String
    let identifier: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(message)
            }
            .accessibilityIdentifier(identifier)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onClose)
                        .accessibilityIdentifier("share.closeButton")
                }
            }
        }
    }
}
