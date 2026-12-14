//
//  Project__2App.swift
//  Project #2
//
//  Created by Alex on 8.05.25.
//

import OSLog
import SwiftData
import SwiftUI
import TipKit

@main
struct Project2App: App {

    @AppStorage("selectedTheme") private var selectedTheme: AppTheme = .system
    @Environment(\.scenePhase) private var scenePhase

    /// Builds the data layer once per process, also with several iPad windows. A normal launch
    /// first asks iCloud how to open the store (BUG-38, spec 15). A failure shows an error
    /// screen instead of crashing (DM-17).
    @State private var bootstrap = AppBootstrap()

    init() {
        Self.configureTips()
    }

    /// TipKit (BUG-35). UI tests start with no tips shown and a fresh tip store, so no popover
    /// covers what they tap; `-UITestsShowUnpinTip` (Debug) shows the unpin tip for its test.
    /// The unit test host shows no UI, so it doesn't set TipKit up.
    private static func configureTips() {
        guard !LaunchConfiguration.isUnitTestHost else { return }
        if LaunchConfiguration.isUITesting {
            try? Tips.resetDatastore()
            #if DEBUG
            // With the argument tips behave as in a release build on a first launch (a fresh
            // store, no forcing), so the test also proves that Close ends the tip.
            // `showTipsForTesting` would keep re-presenting it on iPad after Close.
            if !LaunchConfiguration.showsUnpinTip {
                Tips.hideAllTipsForTesting()
            }
            #else
            Tips.hideAllTipsForTesting()
            #endif
        }
        do {
            try Tips.configure()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Project2", category: "App")
                .error("Could not configure tips: \(error.localizedDescription, privacy: .public)")
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch bootstrap.phase {
                case .checking:
                    // Usually well under a second: the iCloud account check (BUG-38).
                    Color(.systemBackground).ignoresSafeArea()
                case .askingKeepOrDelete:
                    KeepOrDeleteLocalCopyView(
                        keep: { bootstrap.keepLocalCopy() },
                        delete: { bootstrap.deleteLocalCopy() }
                    )
                case .ready(.success(let environment)):
                    ContentView()
                        .modelContainer(environment.container)
                        .environment(environment.store)
                        .environment(environment.uiState)
                        .environment(environment.settings)
                        .environment(environment.linkPreviews)
                        .environment(\.linkOpener, environment.linkOpener)
                        .environment(environment.tipJar)
                        .environment(environment.iCloudSync)
                        .environment(environment.reviewPrompter)
                        // Items saved by the Share Extension (SE-10, SE-10a).
                        .onAppear { environment.startShareInbox() }
                        .onChange(of: scenePhase) { _, phase in
                            if phase == .active { environment.pullSharedItems() }
                        }
                case .ready(.failure(let error)):
                    StartupErrorView(error: error)
                }
            }
            // BUG-32, SC-11: the theme is set on the window itself, not with
            // `.preferredColorScheme`, which left an open sheet one choice behind.
            .background { WindowAppearance(style: selectedTheme.userInterfaceStyle) }
            .task { await bootstrap.start() }
        }
        .commands { PlannerCommands() }
    }
}

/// Builds `AppEnvironment` once per process (BUG-38, spec 15).
///
/// - Tests: at once, in `init` (in-memory store, no CloudKit, no wait).
/// - Normal launch: asks the iCloud account first (`ICloudSyncMonitor.launchAccount`), then
///   `LaunchDecision` picks CloudKit, local-only, or the "Keep / Delete" question.
/// Every window's `.task` calls `start()`; only the first call builds (iPad windows share it).
@MainActor
@Observable
final class AppBootstrap {
    enum Phase {
        case checking
        case askingKeepOrDelete
        case ready(Result<AppEnvironment, any Error>)
    }

    private(set) var phase: Phase = .checking

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The store waiting for the "Keep / Delete" answer; `nil` in a UI test (in-memory store).
    @ObservationIgnored private var pendingLocation: StoreLocation?
    @ObservationIgnored private let syncState = SyncLaunchState(defaults: .standard)
    @ObservationIgnored private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Project2", category: "Persistence")

    init() {
        if LaunchConfiguration.isUITesting, LaunchConfiguration.asksKeepOrDelete {
            // `-UITests -UITestsAskKeepOrDelete`: the question over the seed data (IO-05 UI test).
            phase = .askingKeepOrDelete
        } else if LaunchConfiguration.isUITesting || LaunchConfiguration.isUnitTestHost {
            finish(Result { try AppEnvironment.makeForTests() })
        }
    }

    /// Every window calls this; only the first call of a normal launch does the work.
    func start() async {
        guard case .checking = phase else { return }
        if task == nil {
            task = Task { await launch() }
        }
        await task?.value
    }

    private func launch() async {
        let location = AppEnvironment.storeLocationAfterMigration()
        #if DEBUG
        if LaunchConfiguration.wantsDemoDataOnDisk {
            // App Preview video A (spec 18 DD-6): demo lists in the on-disk store, never synced,
            // so they can't reach an iCloud account signed in on the recording simulator.
            logger.notice("Demo data on disk: iCloud sync off for this launch")
            finish(Result { try AppEnvironment.makeWithDemoDataOnDisk(location: location) })
            return
        }
        #endif
        let account: ICloudAccount = location.usesCloudKit ? await ICloudSyncMonitor.launchAccount() : .unavailable
        let decision = LaunchDecision.decide(buildSyncs: location.usesCloudKit, account: account,
                                             syncedSinceLastAnswer: syncState.syncedSinceLastAnswer)
        // Spec 15 §8: the line to look for in Console.app when testing on a device.
        logger.notice("iCloud account at launch: \(String(describing: account), privacy: .public); ubiquity token: \(FileManager.default.ubiquityIdentityToken != nil, privacy: .public); decision: \(String(describing: decision), privacy: .public)")
        switch decision {
        case .sync, .local:
            syncState.record(decision)
            open(location, syncs: decision == .sync)
        case .askKeepOrDelete:
            pendingLocation = location
            phase = .askingKeepOrDelete
        }
    }

    /// "Keep on this device": the same file, without CloudKit, from now on until iCloud is back.
    func keepLocalCopy() {
        guard case .askingKeepOrDelete = phase else { return }
        logger.notice("iCloud off: keeping the lists on this device")
        syncState.keptLocalCopy()
        guard let location = pendingLocation else {
            finish(Result { try AppEnvironment.makeForTests() })
            return
        }
        open(location, syncs: false)
    }

    /// "Delete from this device": the store file goes before anything opens it; iCloud keeps its copy.
    func deleteLocalCopy() {
        guard case .askingKeepOrDelete = phase else { return }
        logger.notice("iCloud off: deleting the lists from this device")
        guard let location = pendingLocation else {
            finish(Result { try AppEnvironment.makeForTests(seeded: false) })
            return
        }
        do {
            try Persistence.destroyStore(at: location)
        } catch {
            // Nothing was deleted, or not all of it: keep asking next time, open nothing now.
            finish(.failure(error))
            return
        }
        syncState.deletedLocalCopy(resetting: [ShareInbox.tokenKey, ICloudSyncMonitor.hasImportedKey])
        open(location, syncs: false)
    }

    private func open(_ location: StoreLocation, syncs: Bool) {
        pendingLocation = nil
        finish(Result { try AppEnvironment.make(location: location, syncs: syncs) })
    }

    private func finish(_ result: Result<AppEnvironment, any Error>) {
        phase = .ready(result)
        if case .failure(let error) = result {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Project2", category: "App")
                .fault("Could not open the data store: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Everything the views need from the data layer.
@MainActor
struct AppEnvironment {
    let container: ModelContainer
    let store: PlannerStore
    let uiState: LocalUIState
    let settings: AppSettings
    let linkPreviews: LinkPreviewService
    let linkOpener: LinkOpener
    /// `nil` unless the Tip Jar is on (spec 12, `TipJarConfig`).
    let tipJar: TipJar?
    /// iCloud account status and the first import (SC-10, DM-27, DM-28).
    let iCloudSync: ICloudSyncMonitor
    /// Items saved by the Share Extension; `nil` in tests (in-memory store, no extension).
    let shareInbox: ShareInbox?
    /// When to ask for an App Store rating (spec 16 D-12); off in tests.
    let reviewPrompter: ReviewPrompter

    /// `-UITests`: in-memory store with `SeedData` (`DemoData` with `-UITestsDemoData`);
    /// `seeded: false` (or `-UITestsEmptyStore`) leaves it empty.
    /// Unit test host: empty in-memory store.
    /// Tests never touch CloudKit.
    static func makeForTests(seeded: Bool = true) throws -> AppEnvironment {
        if LaunchConfiguration.isUITesting {
            let container = try Persistence.makeInMemoryContainer()
            if !seeded {
                // An empty store: "Delete from this device" in the IO-05 UI test.
            } else if LaunchConfiguration.wantsDemoData {
                // App Store screenshots (spec 13 §5.4): their own lists, in the launch language.
                let pictures = LaunchConfiguration.demoPicturesDirectory.map(DemoData.loadPictures(from:)) ?? [:]
                let lists = try DemoData.populate(container.mainContext, language: .forLaunch(), pictures: pictures)
                if LaunchConfiguration.wantsDemoDataWithoutArchive {
                    try DemoData.removeArchived(lists, from: container.mainContext)
                }
            } else if !LaunchConfiguration.wantsEmptyStore {
                let lists = try SeedData.populate(container.mainContext)
                let extraGroups = LaunchConfiguration.alexExtraGroupNames
                if !extraGroups.isEmpty {
                    try SeedData.appendGroups(extraGroups, to: lists.alex, context: container.mainContext)
                }
                let archived = LaunchConfiguration.archivedSeedListNames
                if !archived.isEmpty {
                    try SeedData.archive(archived, context: container.mainContext)
                }
                if let count = LaunchConfiguration.linkRowCount {
                    try SeedData.populateLinkRows(container.mainContext, count: count)
                }
            }
            // Volatile settings: the main currency comes from the test's -AppleLocale.
            return make(container: container, uiState: .inMemory(), settings: .inMemory(), location: nil)
        }
        // Unit test host: the unit tests build their own containers; the host app only needs to start.
        return make(container: try Persistence.makeInMemoryContainer(), uiState: .inMemory(),
                    settings: .inMemory(), location: nil)
    }

    /// Normal launch: the on-disk store in the App Group folder, with CloudKit only when
    /// `LaunchDecision` said so (BUG-38, spec 15). `location` is the build's own (`usesCloudKit`
    /// = this build syncs), so Settings still shows why sync is off.
    static func make(location: StoreLocation, syncs: Bool) throws -> AppEnvironment {
        let container = try Persistence.makeContainer(at: location.syncing(syncs))
        // The main currency is mirrored into the App Group for the Share Extension (SE-18).
        return make(container: container, uiState: LocalUIState(),
                    settings: AppSettings(sharedDefaults: SharedDefaults.appGroup), location: location,
                    storeSyncs: syncs, shareInbox: ShareInbox(context: container.mainContext))
    }

    #if DEBUG
    /// `-UITestsDemoDataOnDisk` (spec 18 DD-6): the normal on-disk store without CloudKit,
    /// filled with `DemoData` in the launch language if it has no lists yet.
    static func makeWithDemoDataOnDisk(location: StoreLocation) throws -> AppEnvironment {
        let environment = try make(location: location, syncs: false)
        let pictures = LaunchConfiguration.demoPicturesDirectory.map(DemoData.loadPictures(from:)) ?? [:]
        if try DemoData.populateIfEmpty(environment.container.mainContext, language: .forLaunch(), pictures: pictures) {
            // Video A (§3.3): the real Share Extension preselects Kitchen Renovation → Furniture
            // as the "last used" list, as after one earlier share, with no throwaway take.
            ShareDefaults(defaults: SharedDefaults.appGroup)
                .recordSave(listID: DemoData.renovationListID, groupID: DemoData.furnitureGroupID)
        }
        return environment
    }
    #endif

    /// The store location for this launch, after moving a store left in the app's own
    /// folder by a build without the App Group (`StoreMigrator`). If the move fails, this
    /// launch keeps the old folder so no data is left behind; the next launch tries again.
    static func storeLocationAfterMigration() -> StoreLocation {
        let location = StoreLocation.current()
        let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Project2", category: "Persistence")
        do {
            let outcome = try StoreMigrator.moveStoreIfNeeded(
                named: Persistence.storeName, from: URL.applicationSupportDirectory, to: location.directory)
            if case .moved(let names) = outcome {
                logger.notice("Moved the store to the App Group folder: \(names, privacy: .public)")
            }
            return location
        } catch {
            logger.error("Could not move the store to the App Group folder: \(error.localizedDescription, privacy: .public)")
            return StoreLocation(directory: URL.applicationSupportDirectory, usesCloudKit: location.usesCloudKit)
        }
    }

    private static func make(container: ModelContainer, uiState: LocalUIState, settings: AppSettings,
                             location: StoreLocation?, storeSyncs: Bool = true,
                             shareInbox: ShareInbox? = nil) -> AppEnvironment {
        let store = PlannerStore(
            context: container.mainContext,
            mainCurrencyCode: { [settings] in settings.mainCurrencyCode }
        )
        // `-UITests` and unit test hosts never fetch from the network (LP-13).
        let linkPreviews = LinkPreviewService(fetcher: LinkFetcherKind.current.makeFetcher(), store: store)
        // `-UITests -UITestsRecordOpenedLinks` records links instead of opening Safari.
        let linkOpener = LinkOpener.forLaunch(arguments: ProcessInfo.processInfo.arguments)
        // Flag off: no store, no `Transaction.updates` listener, no StoreKit call (TJ-02).
        // UI tests get a fresh "has tipped" mark every launch.
        let tipJar = TipJar.forLaunch(
            isEnabled: TipJarConfig.isEnabled(),
            defaults: LaunchConfiguration.isUITesting ? TipJar.volatileDefaults() : .standard,
            makeStore: { TipJarConfig.makeStore() }
        )
        let iCloudSync = ICloudSyncMonitor.forLaunch(location: location, storeSyncs: storeSyncs)
        iCloudSync.start()
        // D-12: the store reports moments of success; UI tests and the unit test host never prompt.
        let reviewPrompter = ReviewPrompter.forLaunch()
        store.onReviewMoment = { [reviewPrompter] in reviewPrompter.note($0) }
        return AppEnvironment(container: container, store: store, uiState: uiState, settings: settings,
                              linkPreviews: linkPreviews, linkOpener: linkOpener, tipJar: tipJar,
                              iCloudSync: iCloudSync, shareInbox: shareInbox, reviewPrompter: reviewPrompter)
    }

    /// Listens for the extension's "saved" signal and picks up what it saved while the app
    /// was not running.
    func startShareInbox() {
        guard shareInbox != nil else { return }
        ShareSignal.observe { [self] in pullSharedItems() }
        pullSharedItems()
    }

    /// Brings the extension's new items into the app and fetches their pictures right away
    /// instead of waiting for their rows to appear (LP-01b).
    func pullSharedItems() {
        guard let shareInbox else { return }
        for id in shareInbox.pull() {
            if let item = store.item(withID: id) {
                linkPreviews.fetchIfNeeded(for: item)
            }
        }
    }
}

/// Applies the Appearance setting to the window this view is in (BUG-32, SC-11).
///
/// `.preferredColorScheme` on the root did not reliably re-render a sheet that was already
/// presented (Settings), and going back to "Match device" (`nil`) was the worst case: the
/// sheet kept the previous scheme. `overrideUserInterfaceStyle` on the window is UIKit's own
/// switch: every view controller in the window, presented sheets included, follows it at
/// once, and `.unspecified` hands the choice back to the system. Each window (iPad: every
/// scene) has its own `WindowAppearance`; `@AppStorage` updates all of them together.
private struct WindowAppearance: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> WindowStyleView {
        let view = WindowStyleView()
        view.isUserInteractionEnabled = false
        view.style = style
        return view
    }

    func updateUIView(_ view: WindowStyleView, context: Context) {
        view.style = style
    }

    final class WindowStyleView: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { apply() }
        }

        /// At launch and for a new window the style is set before the view has a window.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}

private struct StartupErrorView: View {
    let error: any Error

    var body: some View {
        ContentUnavailableView {
            Label("Can't open your lists", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Something went wrong while opening the app data. Restart the app; if it keeps happening, please contact support.")
            Text(error.localizedDescription)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("startup.error")
    }
}

/// BUG-38 (spec 15 IO-05): the store held an iCloud account's lists, and that account is gone:
/// iCloud was turned off for Sumwise, or the Apple Account signed out. CloudKit can't tell the
/// two apart, so the user decides, as in Apple's own apps. Shown before the store is opened.
private struct KeepOrDeleteLocalCopyView: View {
    let keep: () -> Void
    let delete: () -> Void

    @State private var isConfirmingDelete = false

    var body: some View {
        ContentUnavailableView {
            Label("iCloud Is Off for Sumwise", systemImage: "icloud.slash")
                .accessibilityIdentifier("icloudOff.title")
        } description: {
            Text("Your lists are still in iCloud. Keep a copy on this device?")
        } actions: {
            Button("Keep on This Device", action: keep)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("icloudOff.keep")
            Button("Delete from This Device", role: .destructive) {
                isConfirmingDelete = true
            }
            .accessibilityIdentifier("icloudOff.delete")
        }
        .confirmationDialog("Delete lists from this device?", isPresented: $isConfirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
                .accessibilityIdentifier("icloudOff.confirmDelete")
        } message: {
            Text("They stay in iCloud and come back when iCloud is on again. Changes that haven't reached iCloud yet are lost.")
        }
    }
}
