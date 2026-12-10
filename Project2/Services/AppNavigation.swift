//
//  AppNavigation.swift
//  Project2
//
//  Navigation state of one window (spec 08): which list is selected in the
//  split view, and deleting or archiving a list that is on screen safely
//  (DM-18, AD-05, spec 10 AR-12).
//
//  It lives at the root of the scene, not inside a pushed view, so the
//  selection survives a size-class change (fold/unfold of iPhone Duo, iPad
//  rotation, Stage Manager resize; AD-04). It is never persisted: a new launch
//  of the process starts with no selection, i.e. on Home (spec 14 §2, D3 = C).
//

import Foundation
import Observation

@MainActor
@Observable
final class AppNavigation {
    /// The list shown in the detail column. On a compact iPhone a non-`nil`
    /// value means the list is pushed; going back sets it to `nil`.
    ///
    /// Every change goes through here (Home's selection binding, `select`, back, Undo,
    /// delete / archive, a list that went missing), so this is where the Duplicate toast
    /// ends when the user leaves the copy (HM-41). State, not the copy screen's
    /// `onDisappear`: on a slow device the pushed screen can be torn down and rebuilt
    /// while it is still the selection, and that killed the toast before it was shown.
    var selectedListID: UUID? {
        didSet {
            if let recent = recentDuplicate, selectedListID != recent.copyID {
                recentDuplicate = nil
            }
            // A reveal is for one list: leaving it before it was taken drops it.
            if let reveal = requestedReveal, selectedListID != reveal.listID {
                requestedReveal = nil
            }
        }
    }

    /// A jump from a Home search result (spec 16 §6, SR-20…SR-29): the list screen takes it
    /// once (`takeReveal`) when it appears, or at once if it is already on screen (iPad).
    /// Never persisted: a new launch reveals nothing (SR-29).
    private(set) var requestedReveal: RevealRequest?

    /// Screens pushed in Home's column (the sidebar): only the Archive today (spec 10, AR-14).
    var sidebarPath: [SidebarRoute] = []

    /// What happens to a list once its detail screen has closed.
    enum PendingAction: Equatable {
        case delete
        case archive
    }

    /// The copy just made by Duplicate, while its "Copy created · Undo" toast is up (HM-41).
    /// A new Duplicate replaces it (HM-43).
    private(set) var recentDuplicate: RecentDuplicate?

    /// A list waiting for its detail screen to close before it is deleted or archived.
    @ObservationIgnored private var pending: (list: ListModel, action: PendingAction)?

    /// The action waiting for the detail to close, if any (for tests).
    var pendingAction: PendingAction? { pending?.action }

    init(selectedListID: UUID? = nil) {
        self.selectedListID = selectedListID
    }

    /// Opens the Archive in Home's column (AR-14).
    func showArchive() {
        sidebarPath = [.archive]
    }

    // MARK: - Deep links (spec 14 HT-12, HT-13)

    /// A template asked for by a `sumwise://template/…` link, until Home turns it into its
    /// List Info sheet (`takeTemplateRequest`). `ContentView` sets it in `.onOpenURL`.
    private(set) var requestedTemplate: ListTemplate?

    /// A link opened while this window is in front. With a list open nothing happens (HT-13):
    /// the user may be typing in it (inline add, a group name), or have one of its sheets up,
    /// and a sheet over Home must never cost them that. The app just comes to the front.
    /// So on iPhone the link works from Home; on iPad only while no list is selected.
    func open(_ link: DeepLink) {
        guard selectedListID == nil else { return }
        switch link {
        case .template(let template): requestedTemplate = template
        }
    }

    /// Hands the requested template to Home once and forgets it. `homeIsBusy`: Home already
    /// shows a sheet or a dialog; then the request is dropped, never shown later (HT-13).
    func takeTemplateRequest(homeIsBusy: Bool) -> ListTemplate? {
        guard let template = requestedTemplate else { return nil }
        requestedTemplate = nil
        return homeIsBusy || selectedListID != nil ? nil : template
    }

    func select(_ list: ListModel) {
        selectedListID = list.uuid
    }

    /// Opens `listID` and asks its screen to scroll to `target` and highlight it (SR-20). iPhone
    /// pushes the list; iPad shows it in the detail column, or reveals at once if it is open.
    /// `opensItem`: "Edit Item…" in the result's menu also opens the item card (SR-18).
    func reveal(_ target: RevealTarget, inList listID: UUID, opensItem: Bool = false) {
        selectedListID = listID
        requestedReveal = RevealRequest(listID: listID, target: target, opensItem: opensItem)
    }

    /// ⌘F presses (spec 16 SR-59). The open list opens its own search; with no list open, Home
    /// opens its search. A counter, not a closure in `FocusedValues`: a closure is a new value
    /// on every render, and publishing one from Home re-rendered it without end.
    private(set) var findRequests = 0

    func requestFind() {
        findRequests += 1
    }

    /// Hands the reveal for `listID` to its screen once and forgets it.
    func takeReveal(for listID: UUID) -> RevealRequest? {
        guard let request = requestedReveal, request.listID == listID else { return nil }
        requestedReveal = nil
        return request
    }

    /// Duplicates `list` and opens the copy (spec 02 HM-39, spec 10 AR-04): iPhone pushes it,
    /// iPad shows it in the detail column. The same from every place: Home's tiles, rows and
    /// search, the Archive and the open list's ⋯. A copy is made to be changed, so it opens
    /// for editing at once; the toast's Undo takes it back (HM-41, HM-42).
    @discardableResult
    func openDuplicate(of list: ListModel, using store: any PlannerStoring) -> ListModel {
        let previous = selectedListID
        let copy = store.duplicateList(list)
        recentDuplicate = RecentDuplicate(copyID: copy.uuid, originalName: list.name,
                                          previousSelection: previous)
        select(copy)
        return copy
    }

    /// Undo in the toast (HM-42): deletes the copy and goes back to where the user was, the
    /// list open before (iPad detail, or the original after ⋯ → Duplicate) or nothing (iPhone:
    /// Home or the Archive; iPad: "Select a List"). The copy is on screen, so it is deleted
    /// once its screen has closed (DM-18).
    func undoDuplicate(_ copy: ListModel, using store: any PlannerStoring) {
        guard let recent = recentDuplicate, recent.copyID == copy.uuid else { return }
        recentDuplicate = nil
        if isSelected(copy) {
            pending = (copy, .delete)
            selectedListID = recent.previousSelection
        } else {
            store.deleteList(copy)
        }
    }

    /// The toast's time is up: the copy stays (HM-43). Leaving the copy ends the toast in
    /// `selectedListID`'s `didSet`.
    func dismissDuplicateToast(_ id: RecentDuplicate.ID) {
        if recentDuplicate?.id == id { recentDuplicate = nil }
    }

    func isSelected(_ list: ListModel) -> Bool {
        selectedListID == list.uuid
    }

    /// Deletes `list`. If it is shown in the detail column, the detail is
    /// closed first and the list is deleted once it is gone (DM-18): a view
    /// must never read a deleted model.
    func requestDeletion(of list: ListModel, using store: any PlannerStoring) {
        request(.delete, of: list, using: store)
    }

    /// Archives `list` (AR-12). If it is open, its screen closes first (pop on iPhone,
    /// "Select a List" on iPad) and the list is archived once it is gone: the user asked
    /// to put it away, so it doesn't stay open with the Archived banner.
    func requestArchive(of list: ListModel, using store: any PlannerStoring) {
        request(.archive, of: list, using: store)
    }

    /// Called by the detail column when the list screen disappeared.
    func detailDidClose(using store: any PlannerStoring) {
        guard let (list, action) = pending else { return }
        pending = nil
        perform(action, on: list, using: store)
    }

    private func request(_ action: PendingAction, of list: ListModel, using store: any PlannerStoring) {
        if isSelected(list) {
            pending = (list, action)
            selectedListID = nil
        } else {
            perform(action, on: list, using: store)
        }
    }

    private func perform(_ action: PendingAction, on list: ListModel, using store: any PlannerStoring) {
        switch action {
        case .delete: store.deleteList(list)
        case .archive: store.archiveList(list)
        }
    }

    /// Drops a selection that points to a list that no longer exists: deleted
    /// here or on another device (iCloud).
    func dropSelectionIfMissing(existing ids: Set<UUID>) {
        if let id = selectedListID, !ids.contains(id) {
            selectedListID = nil
        }
    }
}

/// A copy made by Duplicate, remembered for its toast's Undo (HM-41, HM-42).
struct RecentDuplicate: Identifiable, Equatable {
    let id = UUID()
    let copyID: UUID
    /// The toast names the original: "Copy of “Eva” created".
    let originalName: String
    /// The list open before Duplicate, shown again after Undo; `nil` = none.
    let previousSelection: UUID?
}

/// A screen pushed in Home's column of the split view.
enum SidebarRoute: Hashable {
    case archive
}
