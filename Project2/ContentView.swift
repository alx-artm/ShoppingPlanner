//
//  ContentView.swift
//  Project2
//
//  Root of a window (spec 08): a two-column `NavigationSplitView`.
//  Sidebar = Home (lists), detail = the selected list or a placeholder.
//  On a compact iPhone the split view collapses into a stack by itself
//  (Home → push list); on iPad and the unfolded iPhone Duo both columns show.
//

import StoreKit
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(PlannerStore.self) private var store
    @Query private var lists: [ListModel]

    /// One per window, at the root, so the selection survives size-class changes (AD-04)
    /// while the process is alive. Deliberately not persisted (no `@SceneStorage`):
    /// every new launch of the process opens Home with no list selected (spec 14 §2, D3 = C).
    @State private var navigation = AppNavigation()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        NavigationSplitView {
            // Its own stack, so the Archive opens inside this column (spec 10, AR-14):
            // iPhone pushes it over Home, iPad keeps it in the sidebar.
            NavigationStack(path: $navigation.sidebarPath) {
                HomeView()
                    .navigationDestination(for: SidebarRoute.self) { route in
                        switch route {
                        case .archive: ArchiveView()
                        }
                    }
            }
            .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 480)
        } detail: {
            detail
        }
        .environment(navigation)
        // ⌘F (spec 16 SR-59) asks the navigation, which tells the list or Home.
        .focusedSceneValue(\.appNavigation, navigation)
        // BUG-34: read here, at the window, not in the sidebar column, whose own size class
        // need not be the window's.
        .environment(\.showsListSelection, horizontalSizeClass == .regular)
        // `-UITests -UITestsShareComposer <scenario>` only (spec 06 B.5).
        .modifier(ShareComposerTestHost())
        // `sumwise://template/holidayGifts` (spec 14 HT-11…HT-13): only this window gets the
        // URL (HT-14). Not state restoration: a cold launch still starts on Home (D3 = C), and
        // the List Info sheet opens over it. An unknown link only brings the app to the front.
        .onOpenURL { url in
            if let link = DeepLink(url: url) { navigation.open(link) }
        }
        .safeAreaInset(edge: .top) {
            if let message = store.lastErrorMessage {
                ErrorBanner(message: message) { store.clearError() }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: store.lastErrorMessage)
        .onChange(of: lists.map(\.uuid)) { _, ids in
            navigation.dropSelectionIfMissing(existing: Set(ids))
        }
        // D-12: the App Store review prompt, after a moment of success.
        .modifier(ReviewPromptPresenter())
    }

    @ViewBuilder
    private var detail: some View {
        if let id = navigation.selectedListID, let list = lists.first(where: { $0.uuid == id }) {
            ListViewInside(list: list)
                .id(list.uuid)
                // A list deleted while open is deleted only now (DM-18, AD-05).
                .onDisappear { navigation.detailDidClose(using: store) }
        } else {
            ContentUnavailableView {
                Label("Select a List", systemImage: "cart")
            } description: {
                Text("Choose a list to see its groups and items.")
            }
            .accessibilityIdentifier("detail.placeholder")
            .onAppear { navigation.detailDidClose(using: store) }
        }
    }
}

extension EnvironmentValues {
    /// Home marks the open list (row outline, tile ring) only when it is open next to the
    /// sidebar: regular width (iPad, iPhone Duo unfolded). On a compact iPhone the list is
    /// pushed over Home, so there is nothing "open next to" it to mark (BUG-34, BUG-37).
    @Entry var showsListSelection = false
}

/// Non-blocking message for a failed save (DM-17).
private struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: onDismiss)
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("errorBanner.dismissButton")
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("errorBanner")
    }
}

/// D-12: shows the App Store review prompt about a second after a moment of success, once the
/// UI is calm: no sheet, alert or menu presented and no keyboard up. If it doesn't calm down
/// within `attempts` seconds the moment is dropped (`ReviewPrompter.skip`), so the prompt
/// never cuts into what the user is doing. Each window has one; the first to ask wins.
private struct ReviewPromptPresenter: ViewModifier {
    /// `nil` in previews: no prompt.
    @Environment(ReviewPrompter.self) private var prompter: ReviewPrompter?
    @Environment(\.requestReview) private var requestReview
    @State private var keyboardIsUp = false

    private static let delay = Duration.seconds(1)
    private static let attempts = 10

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardIsUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardIsUp = false
            }
            // A new id cancels the wait: the prompt was shown elsewhere, or a deferral started (SR-80).
            .task(id: prompter?.shouldPrompt ?? false) {
                guard let prompter, prompter.shouldPrompt else { return }
                for _ in 0..<Self.attempts {
                    try? await Task.sleep(for: Self.delay)
                    guard !Task.isCancelled, prompter.shouldPrompt else { return }
                    if !keyboardIsUp && !Self.isPresenting {
                        requestReview()
                        prompter.didPrompt()
                        return
                    }
                }
                prompter.skip()
            }
    }

    /// A sheet, alert, confirmation dialog or popover is on screen (or on its way) in a window.
    private static var isPresenting: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }
}

#Preview {
    ContentView()
        .sampleDataEnvironment()
}
