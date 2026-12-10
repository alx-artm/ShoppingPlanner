//
//  HomeView.swift
//  Project2
//
//  Home, B-hybrid (spec 02, UX_REVIEW §13B): one `List` with a "Pinned"
//  section of tiles and an "All Lists" section of rows. It is the sidebar of
//  the split view (spec 08): tapping a list selects it, which pushes it on a
//  compact iPhone and shows it in the detail column on iPad / iPhone Duo.
//
//  BUG-27: the tile grid is one `List` row, and `List` turns any `.contextMenu`
//  inside a row into the context menu of the whole cell. With several tiles in
//  the row, a long press lifted the whole grid and every tile's menu acted on
//  one list. So a tile is not a `Button` + `.contextMenu` but a `Menu` with a
//  `primaryAction`: tap opens the list, long press opens the menu of that tile.
//  A `Menu` is its own control, so the cell never takes it over. Rows (All
//  Lists, and Pinned in reorder mode or at accessibility sizes) keep the real
//  `.contextMenu`, swipes and reordering: one list per cell, nothing to mix up.
//
//  Reordering is a mode (HM-32…HM-35): ⋯ → "Reorder Lists" shows the system
//  handles, and Done ends it. It is not a nav-bar "Edit" button, because Home
//  has nothing else to edit: a list's details are "List Info" (HM-36).
//
//  Archived lists (spec 10) are not in Pinned / All Lists. The last section is
//  one "Archive N" row that opens the Archive in this column.
//
//  Search (spec 16): lists, groups and items by name, items also by note and link host.
//  While searching, the sections are Lists · Groups · Items · In Archive (SR-09); a group or
//  item result opens its list. The matching is in `SearchResults`, the index is kept by
//  `SearchIndexCache` and rebuilt only when the data changes (SR-50).
//

import SwiftData
import SwiftUI
import TipKit

struct HomeView: View {
    @Environment(PlannerStore.self) private var store
    @Environment(AppNavigation.self) private var navigation
    @Environment(ICloudSyncMonitor.self) private var iCloudSync
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @Environment(\.linkOpener) private var linkOpener
    /// Regular width only: the open list is outlined (BUG-34, BUG-37).
    @Environment(\.showsListSelection) private var showsListSelection

    @Query private var lists: [ListModel]

    /// The text in the search field.
    @State private var query = ""
    /// `query` once typing paused (SR-50): what the results are for.
    @State private var searchedQuery = ""
    /// The search index, rebuilt only when the data changes (SR-50).
    @State private var searchCache = SearchIndexCache()
    /// The search result tapped last, marked while its list is open next to the sidebar (SR-26).
    @State private var selectedResult: RevealTarget?
    /// The search field is open; ⌘F opens it when no list is open (SR-59).
    @State private var isSearchPresented = false
    @State private var editMode: EditMode = .inactive
    @State private var sheet: HomeSheet?
    @State private var listToDelete: ListModel?
    /// How long a press on a tile lasts before its menu opens (HM-50, measured, see `tile(_:)`).
    private static let tileMenuPressDuration = 0.42
    /// BUG-35: "Touch and hold a tile to unpin or edit it", once.
    private let unpinTip = UnpinTileTip()

    var body: some View {
        @Bindable var navigation = navigation
        let sections = HomeSections(lists: lists)
        // Spec 16: while searching, Home shows result sections instead of its own (SR-09).
        let results = searchCache.results(for: lists, query: searchedQuery)

        // BUG-37: in reorder mode a tap selects nothing (a constant `nil`), so no list is
        // opened or left selected when the mode ends; the open list (iPad) stays open.
        List(selection: editMode.isEditing ? .constant(nil) : $navigation.selectedListID) {
            if results.isSearching {
                searchResults(results)
            } else {
                homeSections(sections)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .overlay {
            if lists.isEmpty {
                if iCloudSync.isLookingForFirstImport {
                    lookingForICloudListsState
                } else {
                    emptyState
                }
            } else if results.isSearching && results.isEmpty {
                ContentUnavailableView.search(text: searchedQuery)
            }
        }
        .navigationTitle("Lists")
        // M7.5: nothing to search before the first list (HM-14 empty state).
        // SR-56: on regular width the field stays at the top of the sidebar.
        .listSearch(text: $query, isPresented: $isSearchPresented, isEnabled: !lists.isEmpty,
                    alwaysVisible: showsListSelection)
        // SR-59: ⌘F opens this search when no list is open (the open list takes it then).
        .onChange(of: navigation.findRequests) {
            if navigation.selectedListID == nil, navigation.sidebarPath.isEmpty, !lists.isEmpty {
                isSearchPresented = true
            }
        }
        // SR-50: results follow the field 150 ms after the last key; clearing is immediate.
        .task(id: query) {
            if !SearchMatcher.words(of: query).isEmpty {
                try? await Task.sleep(for: SearchResults.typingPause)
                guard !Task.isCancelled else { return }
            }
            searchedQuery = query
        }
        .toolbar { toolbar }
        // HM-35: a list deleted elsewhere (the detail column on iPad) can leave nothing to reorder.
        .onChange(of: canReorder) { _, canReorder in
            if !canReorder { editMode = .inactive }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newList(let draft):
                ListInfoView(mode: .create(draft))
            case .editList(let list):
                ListInfoView(mode: .edit(list))
            case .templates:
                TemplatePickerView { template in
                    // Replacing the item closes the picker and opens List Info (LI-12).
                    self.sheet = .newList(ListDraft(template: template, currencyCode: store.defaultCurrencyCode))
                }
            case .settings:
                SettingsView()
            }
        }
        .deleteListConfirmation($listToDelete, identifierPrefix: "home") { list in
            // Closes the detail first if this list is open there (HM-10, DM-18).
            navigation.requestDeletion(of: list, using: store)
        }
        // A `sumwise://template/…` link (HT-12): the same List Info as From Template → pick.
        // `initial`: on a cold launch the URL can arrive before Home is on screen. With a
        // sheet or the delete dialog already up the link does nothing (HT-13).
        .onChange(of: navigation.requestedTemplate, initial: true) {
            let homeIsBusy = sheet != nil || listToDelete != nil
            if let template = navigation.takeTemplateRequest(homeIsBusy: homeIsBusy) {
                sheet = .newList(ListDraft(template: template, currencyCode: store.defaultCurrencyCode))
            }
        }
    }

    /// Home without a query: Pinned, All Lists, the Archive row (spec 02, spec 10).
    @ViewBuilder
    private func homeSections(_ sections: HomeSections) -> some View {
            if !sections.pinned.isEmpty {
                Section {
                    if showsPinnedAsRows {
                        ForEach(sections.pinned) { list in
                            row(list, in: sections.pinned)
                        }
                        .onMove(perform: editMode.isEditing
                                ? { store.moveList(in: sections.pinned, fromOffsets: $0, toOffset: $1) } : nil)
                        .moveDisabled(isSearching)
                    } else {
                        pinnedGrid(sections.pinned)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    Text("Pinned")
                } footer: {
                    if sections.exceedsPinnedSoftLimit {
                        // HM-15: a hint, pinning is not blocked.
                        Text("Tip: Home stays tidy with up to 6 pinned lists.")
                            .accessibilityIdentifier("home.pinnedHint")
                    }
                }
            }

            if !sections.others.isEmpty {
                Section("All Lists") {
                    ForEach(sections.others) { list in
                        row(list, in: sections.others)
                    }
                    // Reordering only in reorder mode: outside it, a long press is the context menu,
                    // and a drag lift competing with it left the menu stuck (the app never idled).
                    .onMove(perform: editMode.isEditing
                            ? { store.moveList(in: sections.others, fromOffsets: $0, toOffset: $1) } : nil)
                    .moveDisabled(isSearching)
                }
            }

            if sections.showsNoActiveLists {
                // In the list, not an overlay: the Archive row under it must stay tappable (AR-13).
                Section {
                    noActiveListsState
                        .listRowBackground(Color.clear)
                }
            }

            // AR-09: not a list (no selection, swipe, menu or reordering), hidden in reorder mode.
            if sections.showsArchiveRow && !editMode.isEditing {
                Section {
                    archiveRow(count: sections.archivedCount)
                }
            }
    }

    /// The query is not blank: no reordering in the results (SR-17).
    /// SR-80: a review prompt earned by a tick in the results waits until this is `false`
    /// again (Cancel or a cleared field) or Home goes away.
    private var isSearching: Bool {
        !SearchMatcher.words(of: query).isEmpty
    }

    // MARK: - Search results (spec 16)

    /// SR-09: Lists, Groups, Items, In Archive; empty sections are left out. Lists are rows,
    /// pinned ones too, with their Home swipes and menu (SR-10, D-4).
    @ViewBuilder
    private func searchResults(_ results: SearchResults) -> some View {
        let models = Dictionary(lists.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        if !results.lists.isEmpty {
            let found = results.lists.compactMap { models[$0.id] }
            Section {
                ForEach(found) { list in
                    row(list, in: found)
                }
            } header: {
                resultsHeader(Text("Lists"), identifier: "home.searchListsSection")
            }
        }
        if !results.groups.isEmpty {
            Section {
                ForEach(Array(results.groups.enumerated()), id: \.element.id) { index, hit in
                    groupResult(hit, position: SectionRowPosition(index: index, count: results.groups.count))
                }
            } header: {
                resultsHeader(Text("Groups", comment: "Home search results: header of the section with matching groups."),
                              identifier: "home.searchGroupsSection")
            }
        }
        if !results.items.isEmpty {
            Section {
                ForEach(Array(results.items.enumerated()), id: \.element.id) { index, hit in
                    itemResult(hit, position: SectionRowPosition(index: index, count: results.items.count))
                }
            } header: {
                resultsHeader(Text("Items"), identifier: "home.searchItemsSection")
            }
        }
        // SR-14: everything of archived lists, last: their lists (with the Archive's actions,
        // AR-18), then groups, then items.
        if results.hasArchivedResults {
            Section {
                ForEach(results.archivedLists.compactMap { models[$0.id] }) { list in
                    ArchivedListRow(list: list) { listToDelete = list }
                }
                let count = results.archivedLists.count + results.archivedGroups.count + results.archivedItems.count
                let groupsStart = results.archivedLists.count
                let itemsStart = groupsStart + results.archivedGroups.count
                ForEach(Array(results.archivedGroups.enumerated()), id: \.element.id) { index, hit in
                    groupResult(hit, position: SectionRowPosition(index: groupsStart + index, count: count))
                }
                ForEach(Array(results.archivedItems.enumerated()), id: \.element.id) { index, hit in
                    itemResult(hit, position: SectionRowPosition(index: itemsStart + index, count: count))
                }
            } header: {
                resultsHeader(Text("In Archive"), identifier: "home.searchArchiveSection")
            }
        }
    }

    private func resultsHeader(_ title: Text, identifier: String) -> some View {
        title
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(identifier)
    }

    /// SR-11, SR-21: opens the group's list with its header at the top. No swipes; the menu
    /// has only "Show in List".
    private func groupResult(_ hit: SearchResults.GroupHit, position: SectionRowPosition) -> some View {
        let target = RevealTarget.group(hit.id)
        return Button {
            show(target, inList: hit.list.id)
        } label: {
            resultLabel { GroupResultRow(hit: hit, query: searchedQuery) }
        }
        .foregroundStyle(.primary)
        .listRowBackground(selectedResultBackground(target, list: hit.list, position: position))
        .accessibilityAddTraits(isSelectedResult(target, list: hit.list) ? .isSelected : [])
        .accessibilityLabel(Text(verbatim: SearchResultText.groupAccessibilityLabel(hit)))
        .accessibilityIdentifier("search.group.\(hit.id.uuidString)")
        .contextMenu {
            showInListButton(target, list: hit.list)
        }
    }

    /// SR-12, SR-22, D-1: opens the item's list on the highlighted row, not the item card.
    /// S-3 (SR-70): an active list's item has the list's checkbox in front; a tap on it ticks
    /// the item and nothing else. An archived list's item has none (SR-78, D-13 = C).
    private func itemResult(_ hit: SearchResults.ItemHit, position: SectionRowPosition) -> some View {
        let target = RevealTarget.item(hit.id)
        let canToggle = SearchCheckOff.canToggle(hit)
        let toggleName = ItemCheckText.toggleActionName(isComplete: hit.item.isComplete, locale: locale)
        // The checkbox and the row are two borderless buttons, as in the list row: a `List` row
        // with a default-style button runs every button in it on any tap.
        return HStack(alignment: .firstTextBaseline, spacing: ListRowGrid.spacing) {
            if canToggle {
                ItemCheckbox(name: hit.item.name, isComplete: hit.item.isComplete) { toggleBought(hit) }
                    .tint(hit.list.color.ink)
                    .accessibilityIdentifier("search.item.checkbox.\(hit.id.uuidString)")
            }
            Button {
                show(target, inList: hit.list.id)
            } label: {
                resultLabel { ItemResultRow(hit: hit, query: searchedQuery) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isSelectedResult(target, list: hit.list) ? .isSelected : [])
            .accessibilityLabel(Text(verbatim: SearchResultText.itemAccessibilityLabel(hit, locale: locale)))
            // "Bought" / "Must-have" as on the list row (LD-07e, MH-14).
            .accessibilityValue(Text(verbatim: ItemRowText.accessibilityValue(
                isComplete: hit.item.isComplete, isMustHave: hit.item.isMustHave, locale: locale)))
            // SR-76: tick from the row without moving to the checkbox.
            .accessibilityActions {
                if canToggle {
                    Button(toggleName) { toggleBought(hit) }
                }
            }
            .accessibilityIdentifier("search.item.\(hit.id.uuidString)")
        }
        .listRowBackground(selectedResultBackground(target, list: hit.list, position: position))
        .contextMenu {
            // SR-79: the checkbox's action, first.
            if canToggle {
                Button(toggleName, systemImage: ItemCheckText.toggleActionSymbol(isComplete: hit.item.isComplete)) {
                    toggleBought(hit)
                }
                .accessibilityIdentifier("search.menu.toggleBought")
            }
            showInListButton(target, list: hit.list)
            // SR-18, D-1 A+: the card, when the user wants to edit right away.
            Button("Edit Item…", systemImage: "pencil") {
                show(target, inList: hit.list.id, opensItem: true)
            }
            .accessibilityIdentifier("search.menu.editItem")
            if let link = hit.item.link {
                // The shop's app or Safari, as the list row's menu (D4).
                Button("Open Link", systemImage: "safari") { linkOpener.open(link, .external, using: openURL) }
                    .accessibilityIdentifier("search.menu.openLink")
            }
        }
    }

    /// S-3: ticks a result's item as in the list (SR-71). The row keeps its place (SR-73,
    /// `SearchIndexCache`); the query and the keyboard stay (SR-74; D-14 = A, no auto-clear).
    private func toggleBought(_ hit: SearchResults.ItemHit) {
        SearchCheckOff.toggle(hit, using: store)
    }

    /// A result row with the chevron of a row that opens something.
    private func resultLabel(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            content()
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    private func showInListButton(_ target: RevealTarget, list: SearchIndex.ListInfo) -> some View {
        Button("Show in List", systemImage: "list.bullet") { show(target, inList: list.id) }
            .accessibilityIdentifier("search.menu.showInList")
    }

    /// Opens the result's list and reveals the result in it (spec 16 §6): pushed on iPhone, in
    /// the detail column on iPad, where the results stay in the sidebar and the tapped one stays
    /// marked (SR-26). Another result of the same open list only scrolls it.
    private func show(_ target: RevealTarget, inList listID: UUID, opensItem: Bool = false) {
        selectedResult = target
        navigation.reveal(target, inList: listID, opensItem: opensItem)
    }

    /// SR-26: the tapped result, while its list is open next to the sidebar (regular width).
    private func isSelectedResult(_ target: RevealTarget, list: SearchIndex.ListInfo) -> Bool {
        showsListSelection && selectedResult == target && navigation.selectedListID == list.id
    }

    /// The same outlined background as the open list's row (BUG-34).
    @ViewBuilder
    private func selectedResultBackground(_ target: RevealTarget, list: SearchIndex.ListInfo,
                                          position: SectionRowPosition) -> some View {
        if isSelectedResult(target, list: list) {
            SelectedListRowBackground(ink: list.color.ink, position: position)
        }
    }

    /// Whole sections, not the search results: the search only hides rows (HM-32).
    private var canReorder: Bool {
        HomeSections(lists: lists).canReorder
    }

    // MARK: - Pinned

    /// Rows instead of tiles at accessibility text sizes (HM-02) and in reorder mode,
    /// where rows get the system reorder handles (HM-03, HM-33).
    private var showsPinnedAsRows: Bool {
        dynamicTypeSize.isAccessibilitySize || editMode.isEditing
    }

    /// Exactly 2 columns on every width (HM-02, AD-06). `Grid` gives both tiles of
    /// a row the row's height, so tiles of one row are equal (HM-28).
    private func pinnedGrid(_ pinned: [ListModel]) -> some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(TileRow.rows(of: pinned)) { pair in
                GridRow {
                    tile(pair.first, isFirst: pair.first.uuid == pinned.first?.uuid)
                    if let second = pair.second {
                        tile(second, isFirst: false)
                    } else {
                        // Keeps a single tile at half the width.
                        Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                }
            }
        }
    }

    /// Tap opens the list, long press shows the tile's own menu (HM-04, HM-09, BUG-27).
    /// `isFirst`: the first pinned tile, which carries the "touch and hold" tip (BUG-35).
    private func tile(_ list: ListModel, isFirst: Bool) -> some View {
        Menu {
            menu(for: list)
        } label: {
            // Only while the list is open next to the sidebar; never on a compact iPhone (BUG-34).
            ListTileView(list: list, isSelected: showsListSelection && navigation.isSelected(list))
        } primaryAction: {
            navigation.select(list)
        }
        .menuStyle(.button)
        // The label as is, and the press start that prepares the haptic (HM-53).
        .buttonStyle(TileButtonStyle())
        .menuIndicator(.hidden)
        // HM-50: one haptic when the menu opens, like the rows' context menu. `Menu` reports no
        // "opened" moment, so a long press of the same length marks it: on iOS 26.5 and 27.2 the
        // menu opens after a press of 0.42–0.43 s (measured with XCUITest, 0.41 s: no menu and no
        // haptic, 0.43 s: menu and one haptic). A tap never reaches the minimum duration.
        // Only `onEnded` here: an `onChanged` on this gesture took the tap from the `Menu` in
        // a build with the iOS 26 SDK (CI of PR 39), so the press start comes from the style.
        .simultaneousGesture(LongPressGesture(minimumDuration: Self.tileMenuPressDuration).onEnded { _ in
            TileHapticPlayer.menuOpened()
            // The user found the menu: the hint has done its job (BUG-35).
            unpinTip.invalidate(reason: .actionPerformed)
        })
        .accessibilityLabel(Text(verbatim: accessibilityLabel(of: list)))
        .accessibilityAddTraits(navigation.isSelected(list) ? .isSelected : [])
        .accessibilityIdentifier("home.listCard.\(list.name)")
        // HM-16: the menu actions, reachable without a long press.
        .accessibilityAction(named: Text("Unpin")) { togglePin(list) }
        .accessibilityAction(named: Text("List Info")) { sheet = .editList(list) }
        .accessibilityAction(named: Text(ArchiveText.archiveAction)) { archive(list) }
        .accessibilityAction(named: Text("Delete")) { listToDelete = list }
        // BUG-35: the one-time hint that the tile has a menu, on the first tile only. A
        // modifier, not a gesture: the tile's tap and long press stay the `Menu`'s (PR 39).
        .popoverTip(isFirst ? unpinTip : nil, arrowEdge: .top)
    }

    // MARK: - Rows

    /// `section`: the rows of its section, for the selected row's corners (BUG-34).
    private func row(_ list: ListModel, in section: [ListModel]) -> some View {
        NavigationLink(value: list.uuid) {
            ListRowView(list: list)
                // Keeps the texts dark on the outlined selected row; the system would turn
                // them white for its own accent fill.
                .foregroundStyle(Color(.label))
        }
        // M7.5: the open list is outlined in its own color, like its tile (iPad sidebar),
        // instead of the system's accent fill. Not on a compact iPhone (BUG-34, BUG-37).
        .listRowBackground(showsListSelection && navigation.isSelected(list)
                           ? SelectedListRowBackground(ink: list.color.ink, position: position(of: list, in: section))
                           : nil)
        .accessibilityLabel(Text(verbatim: accessibilityLabel(of: list)))
        .accessibilityIdentifier("home.listRow.\(list.name)")
        // BUG-37: in reorder mode a tap doesn't even highlight the row as selected.
        .selectionDisabled(editMode.isEditing)
        .swipeActions(edge: .leading) {
            Button {
                togglePin(list)
            } label: {
                pinLabel(for: list)
            }
            .tint(.yellow)
            .accessibilityIdentifier("home.swipe.togglePin")

            // AR-10: after Pin. No confirmation: Restore undoes it.
            Button {
                archive(list)
            } label: {
                Label(ArchiveText.archiveAction, systemImage: "archivebox")
            }
            .tint(.indigo)
            .accessibilityIdentifier("home.swipe.archive")
        }
        .swipeActions(edge: .trailing) {
            // No destructive role: the row must stay until the deletion is confirmed (HM-10).
            Button {
                listToDelete = list
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
            .accessibilityIdentifier("home.swipe.delete")

            Button {
                sheet = .editList(list)
            } label: {
                Label("List Info", systemImage: "info.circle")
            }
            .tint(.gray)
            .accessibilityIdentifier("home.swipe.edit")
        }
        .contextMenu { menu(for: list) }
    }

    private func position(of list: ListModel, in section: [ListModel]) -> SectionRowPosition {
        SectionRowPosition(index: section.firstIndex { $0.uuid == list.uuid } ?? 0, count: section.count)
    }

    /// The same sentence for the tile and the row of a list (HM-16).
    private func accessibilityLabel(of list: ListModel) -> String {
        ListStatusText(list.summary, currencyCode: list.currencyCode, locale: locale)
            .accessibilityLabel(name: list.name)
    }

    // MARK: - Menus and actions

    /// Context menu of tiles and rows (HM-09).
    @ViewBuilder
    private func menu(for list: ListModel) -> some View {
        Button {
            togglePin(list)
        } label: {
            pinLabel(for: list)
        }
        .accessibilityIdentifier("home.menu.togglePin")

        // "List Info", not "Edit": the same name as in the list's ⋯ menu (HM-36).
        Button("List Info", systemImage: "info.circle") {
            sheet = .editList(list)
        }
        .accessibilityIdentifier("home.menu.edit")

        // HM-39: the copy opens, as from the Archive and the open list's ⋯.
        Button("Duplicate", systemImage: "plus.square.on.square") {
            animated { navigation.openDuplicate(of: list, using: store) }
        }
        .accessibilityIdentifier("home.menu.duplicate")

        ShareLink(item: ListShareText.make(for: list)) {
            Label("Share as Text", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("home.menu.share")

        Divider()

        // AR-10: before Delete, with the other "put away" action. No confirmation (reversible).
        Button(ArchiveText.archiveAction, systemImage: "archivebox") {
            archive(list)
        }
        .accessibilityIdentifier("home.menu.archive")

        Button("Delete", systemImage: "trash", role: .destructive) {
            listToDelete = list
        }
        .accessibilityIdentifier("home.menu.delete")
    }

    private func pinLabel(for list: ListModel) -> some View {
        list.isPinned
            ? Label("Unpin", systemImage: "pin.slash")
            : Label("Pin", systemImage: "pin")
    }

    private func togglePin(_ list: ListModel) {
        animated { store.togglePin(list) }
    }

    /// AR-11, AR-12: leaves its section at once; an open list closes first.
    private func archive(_ list: ListModel) {
        let name = list.name
        animated { navigation.requestArchive(of: list, using: store) }
        ArchiveAnnouncement.archived(name)
    }

    /// The section change animates, unless Reduce Motion is on (HM-08).
    private func animated(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .default, change)
    }

    private func newList() {
        sheet = .newList(ListDraft(currencyCode: store.defaultCurrencyCode))
    }

    // MARK: - Toolbar and empty state

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "gearshape") {
                sheet = .settings
            }
            .accessibilityIdentifier("home.settingsButton")
        }
        if editMode.isEditing {
            // HM-33: only Done while reordering, like `listDetail.reorderDoneButton`.
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", systemImage: "checkmark", role: .confirm) {
                    withAnimation { editMode = .inactive }
                }
                .accessibilityIdentifier("home.reorderDoneButton")
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
            ToolbarItem(placement: .topBarTrailing) {
                // Tap: a new empty list. Long press: the choice with templates (LI-12).
                Menu {
                    Button("New List", systemImage: "plus") { newList() }
                        .accessibilityIdentifier("home.menu.newList")
                    Button("From Template", systemImage: "square.grid.2x2") { sheet = .templates }
                        .accessibilityIdentifier("home.menu.fromTemplate")
                } label: {
                    Label("New List", systemImage: "plus")
                } primaryAction: {
                    newList()
                }
                .accessibilityIdentifier("home.newListButton")
            }
        }
    }

    /// ⋯ of Home (HM-31, HM-32). Always shown, even with no lists: "New from Template"
    /// works then too, and "Reorder Lists" stays visible but disabled.
    private var moreMenu: some View {
        Menu {
            Button("New from Template", systemImage: "square.grid.2x2") { sheet = .templates }
                .accessibilityIdentifier("home.menu.newFromTemplate")
            Button("Reorder Lists", systemImage: "arrow.up.arrow.down") {
                withAnimation { editMode = .active }
            }
            // SR-17: results have no move handles; reordering is for the whole sections.
            .disabled(!canReorder || isSearching)
            .accessibilityIdentifier("home.menu.reorderLists")
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("home.menuButton")
    }

    /// "Archive  N  >", the last section (AR-08). One VoiceOver element: "Archive, 3 lists" (AR-23).
    private func archiveRow(count: Int) -> some View {
        Button {
            navigation.showArchive()
        } label: {
            HStack {
                Label("Archive", systemImage: "archivebox")
                Spacer(minLength: 8)
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Archive, \(count) lists"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.archiveRow")
    }

    /// Every list is archived (AR-13): not the onboarding text, the Archive row stays below.
    private var noActiveListsState: some View {
        ContentUnavailableView {
            Label("No Active Lists", systemImage: "cart")
        } description: {
            Text("Create a new list or restore one from the Archive.")
        } actions: {
            Button("New List") { newList() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("home.emptyActiveState.newListButton")
            Button("Start from Template") { sheet = .templates }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("home.emptyActiveState.templateButton")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.emptyActiveState")
    }

    /// DM-28: a first launch on a new device waits for the lists already in iCloud
    /// instead of offering templates (at most `FirstImportWait.limit`). Never creates demo data.
    private var lookingForICloudListsState: some View {
        ContentUnavailableView {
            Label("Looking for your lists in iCloud…", systemImage: "icloud.and.arrow.down")
        } description: {
            Text("On a new device this can take a few seconds.")
        } actions: {
            ProgressView()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.icloudLookingState")
    }

    /// No lists at all (HM-14). Centered by `ContentUnavailableView` in an overlay (AD-07).
    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Lists Yet", systemImage: "cart")
        } description: {
            Text("Plan purchases for a project, a trip or a celebration, and always see how much is left to buy.")
        } actions: {
            Button("New List") { newList() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("home.emptyState.newListButton")
            Button("Start from Template") { sheet = .templates }
                .accessibilityIdentifier("home.emptyState.templateButton")
        }
        // .contain keeps the buttons' own identifiers (otherwise they inherit this one).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.emptyState")
    }
}

/// BUG-35: unpinning (and List Info, Delete…) is in the tile's long-press menu, which people
/// didn't find. A one-time TipKit popover on the first pinned tile says so; closing it or
/// opening a tile's menu ends it for good. `Tips.configure()` runs at launch (`Project2App`).
struct UnpinTileTip: Tip {
    var title: Text {
        Text("Touch and hold a tile to unpin or edit it")
    }

    var image: Image? {
        Image(systemName: "hand.tap")
    }

    /// BUG-40: a one-time hint. Without a limit TipKit shows it again every time Home
    /// appears until the user taps ✕; one display is enough, then it is gone for good.
    var options: [any TipOption] {
        [Tips.MaxDisplayCount(1)]
    }
}

/// One row of the 2-column tile grid: `[a, b, c]` → `(a, b), (c, nil)`.
private struct TileRow: Identifiable {
    let first: ListModel
    let second: ListModel?

    var id: UUID { first.uuid }

    static func rows(of lists: [ListModel]) -> [TileRow] {
        stride(from: 0, to: lists.count, by: 2).map { index in
            TileRow(first: lists[index], second: index + 1 < lists.count ? lists[index + 1] : nil)
        }
    }
}

/// A pinned tile's button style: the label as is (like `.plain`), plus `prepare()` of the menu's
/// haptic when a press begins (HM-53), so the impact at the menu's opening is on time and full
/// strength. The press comes from the `Menu`'s own button (`isPressed`, which arrives ~0.2 s
/// before the menu opens because the `List` delays touches), not from a gesture, so a tap still
/// belongs to the `Menu` alone (BUG-27). `PlainButtonStyle` is a primitive style, so it cannot
/// be wrapped here.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed { TileHapticPlayer.pressBegan() }
            }
    }
}

/// The sheets Home can show. One `sheet(item:)`, so switching from the template
/// picker to List Info is a single item change.
private enum HomeSheet: Identifiable {
    case newList(ListDraft)
    case editList(ListModel)
    case templates
    case settings

    var id: String {
        switch self {
        case .newList: "newList"
        case .editList(let list): "editList-\(list.uuid)"
        case .templates: "templates"
        case .settings: "settings"
        }
    }
}

#Preview {
    NavigationStack {
        HomeView()
    }
    .sampleDataEnvironment()
}

/// The row of the list open next to the sidebar (iPad): the normal cell, outlined in the
/// list's ink.
///
/// BUG-34: the cell and its outline have the section's own corners, the section's radius
/// (`Radius.card`) on the first row's top and the last row's bottom, square in between,
/// and the outline is concentric with them (radius minus its inset). A fixed 12 pt
/// outline in a square fill was clipped by the section's larger corners.
/// `ConcentricRectangle` doesn't help here: a List row background gets no container shape
/// from its cell, so it resolved to square corners (checked on iOS 26.5).
private struct SelectedListRowBackground: View {
    /// The list's readable color (`FavoriteColor.ink`).
    let ink: Color
    let position: SectionRowPosition

    /// From the cell's edge to the middle of the 2 pt line.
    private static let inset: CGFloat = 3

    var body: some View {
        shape(radius: Radius.card)
            .fill(Color(.secondarySystemGroupedBackground))
            .overlay {
                shape(radius: Radius.card - Self.inset)
                    .stroke(ink, lineWidth: 2)
                    .padding(Self.inset)
            }
    }

    private func shape(radius: CGFloat) -> UnevenRoundedRectangle {
        let top = position.roundsTop ? radius : 0
        let bottom = position.roundsBottom ? radius : 0
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                      bottomTrailingRadius: bottom, topTrailingRadius: top,
                                      style: .continuous)
    }
}

private extension View {
    /// `.searchable` only while there is something to search (M7.5): Home without lists
    /// shows just its empty state. All lists count, archived ones too (search finds them, AR-20).
    /// `alwaysVisible` (regular width, SR-56): at the top of the sidebar, never hidden above
    /// the first row until pulled down. Compact iPhone keeps the system placement.
    @ViewBuilder
    func listSearch(text: Binding<String>, isPresented: Binding<Bool>, isEnabled: Bool,
                    alwaysVisible: Bool) -> some View {
        if isEnabled {
            searchable(text: text, isPresented: isPresented,
                       placement: alwaysVisible ? .navigationBarDrawer(displayMode: .always) : .automatic,
                       prompt: Text("Search Lists and Items", comment: "Home search field prompt (spec 16 SR-19)."))
        } else {
            self
        }
    }
}
