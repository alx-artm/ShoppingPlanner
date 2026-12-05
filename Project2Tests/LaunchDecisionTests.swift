//
//  LaunchDecisionTests.swift
//  Project2Tests
//
//  BUG-38 (spec 15): lists stay on the device when iCloud is off. The store opens with
//  CloudKit only when the account is available at launch; a store that held an account's
//  data asks "Keep / Delete" when the account is gone; "Delete" removes the closed file,
//  never through deletions that would reach iCloud. Nothing here touches CloudKit: the
//  account status is injected and every store lives in its own temporary folder.
//

import CloudKit
import Foundation
import SwiftData
import Testing
@testable import Project2

@Suite("Launch decision (BUG-38)", .tags(.iCloudSync))
struct LaunchDecisionTests {

    // MARK: - Account

    @Test("IO-01 the account status maps to what the launch needs to know", arguments: [
        (CKAccountStatus.available, ICloudAccount.available),
        (.noAccount, .noAccount),
        (.restricted, .unavailable),
        (.temporarilyUnavailable, .unavailable),
        (.couldNotDetermine, .unknown),
    ])
    func accountMapping(status: CKAccountStatus, account: ICloudAccount) {
        #expect(ICloudAccount(status) == account)
    }

    @Test("IO-01 a failed or slow account check is unknown")
    func failedOrSlowCheckIsUnknown() async {
        struct Failure: Error {}
        let failed = await ICloudSyncMonitor.launchAccount(timeout: .seconds(5)) { throw Failure() }
        #expect(failed == .unknown)
        // A CloudKit call that ignores cancellation must not hold the launch past the timeout.
        // Wall-clock bounds are far apart (the call answers after 60 s, the check allows 30 s), so
        // a slow CI runner can't fail it: waiting for the call would take 60 s, the timeout 50 ms.
        let clock = ContinuousClock()
        let start = clock.now
        let slow = await ICloudSyncMonitor.launchAccount(timeout: .milliseconds(50)) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 60) { continuation.resume() }
            }
            return .available
        }
        #expect(slow == .unknown)
        #expect(clock.now - start < .seconds(30))
        let fast = await ICloudSyncMonitor.launchAccount(timeout: .seconds(5)) { .noAccount }
        #expect(fast == .noAccount)
    }

    // MARK: - Decision (spec 15 §7)

    @Test("IO-02 the decision table", arguments: [
        // E2, E4, E5, E6: an available account always syncs.
        (ICloudAccount.available, false, LaunchDecision.sync),
        (.available, true, .sync),
        // E1, E3: the account is gone from a store that synced → ask once.
        (.noAccount, true, .askKeepOrDelete),
        // Answered already, or never synced (E7, E8): stay local, no question.
        (.noAccount, false, .local),
        // E9: not a sign-out → local, never offer to delete.
        (.unavailable, true, .local),
        (.unavailable, false, .local),
        (.unknown, true, .local),
        (.unknown, false, .local),
    ])
    func decisionTable(account: ICloudAccount, synced: Bool, expected: LaunchDecision) {
        #expect(LaunchDecision.decide(buildSyncs: true, account: account, syncedSinceLastAnswer: synced) == expected)
    }

    @Test("IO-02 a build without iCloud is always local", arguments: [ICloudAccount.available, .noAccount, .unavailable, .unknown])
    func buildWithoutICloud(account: ICloudAccount) {
        #expect(LaunchDecision.decide(buildSyncs: false, account: account, syncedSinceLastAnswer: true) == .local)
    }

    @Test("IO-03 a store that syncs in this build opens local-only unless the launch syncs")
    func syncingDropsCloudKit() {
        let location = StoreLocation(directory: URL.temporaryDirectory, usesCloudKit: true)
        #expect(location.syncing(true).usesCloudKit)
        #expect(!location.syncing(false).usesCloudKit)
        #expect(location.syncing(false).storeURL == location.storeURL)
        #expect(!StoreLocation(directory: URL.temporaryDirectory, usesCloudKit: false).syncing(true).usesCloudKit)
    }

    // MARK: - What a launch remembers

    private func volatileState() -> (SyncLaunchState, UserDefaults) {
        let suite = "LaunchDecisionTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (SyncLaunchState(defaults: defaults), defaults)
    }

    @Test("IO-06 a synced launch arms the question; a local one leaves it as it was")
    func recordArms() {
        let (state, _) = volatileState()
        #expect(!state.syncedSinceLastAnswer)
        state.record(.local)
        #expect(!state.syncedSinceLastAnswer)
        state.record(.sync)
        #expect(state.syncedSinceLastAnswer)
        // Q2: a launch closed on the question doesn't answer it → the next launch asks again.
        state.record(.local)
        #expect(state.syncedSinceLastAnswer)
        #expect(LaunchDecision.decide(buildSyncs: true, account: .noAccount,
                                      syncedSinceLastAnswer: state.syncedSinceLastAnswer) == .askKeepOrDelete)
    }

    @Test("IO-06 Keep answers the question: later launches without iCloud stay local quietly")
    func keepAnswers() {
        let (state, _) = volatileState()
        state.record(.sync)
        state.keptLocalCopy()
        #expect(LaunchDecision.decide(buildSyncs: true, account: .noAccount,
                                      syncedSinceLastAnswer: state.syncedSinceLastAnswer) == .local)
        // E2: iCloud is back → sync, and the next loss of the account asks again.
        state.record(.sync)
        #expect(LaunchDecision.decide(buildSyncs: true, account: .noAccount,
                                      syncedSinceLastAnswer: state.syncedSinceLastAnswer) == .askKeepOrDelete)
    }

    @Test("IO-07 Delete answers the question and forgets what pointed into the old store")
    @MainActor
    func deleteForgets() {
        let (state, defaults) = volatileState()
        state.record(.sync)
        defaults.set(true, forKey: ICloudSyncMonitor.hasImportedKey)
        defaults.set(Data([1, 2, 3]), forKey: ShareInbox.tokenKey)
        defaults.set("kept", forKey: "unrelated")
        state.deletedLocalCopy(resetting: [ShareInbox.tokenKey, ICloudSyncMonitor.hasImportedKey])
        #expect(!state.syncedSinceLastAnswer)
        #expect(defaults.object(forKey: ICloudSyncMonitor.hasImportedKey) == nil)
        #expect(defaults.object(forKey: ShareInbox.tokenKey) == nil)
        #expect(defaults.string(forKey: "unrelated") == "kept")
    }

    // MARK: - Settings while the store is local

    @Test("IO-12 an account that comes back mid-launch reads 'sync on next launch', not 'On'")
    func onNextLaunch() {
        let status = ICloudSyncStatus(accountStatus: .available, isSyncActive: true, storeSyncs: false)
        #expect(status == .onNextLaunch)
        #expect(!status.isOn)
        #expect(!status.offersSystemSettings)
        #expect(!FirstImportWait.isWaiting(status: status, hasEverImported: false,
                                           importFinishedThisLaunch: false, timedOut: false))
        // Other statuses don't depend on the store.
        #expect(ICloudSyncStatus(accountStatus: .noAccount, isSyncActive: true, storeSyncs: false) == .noAccount)
        #expect(ICloudSyncStatus(accountStatus: .available, isSyncActive: true) == .on)
    }

    @Test("IO-12 the monitor of a local launch reports an available account as 'next launch'")
    @MainActor
    func monitorOfLocalLaunch() async {
        let monitor = ICloudSyncMonitor(accountStatus: { .available }, storeSyncs: false, firstImportWait: nil,
                                        defaults: ICloudSyncMonitor.volatileDefaults(),
                                        notificationCenter: NotificationCenter())
        await monitor.refreshAccountStatus()
        #expect(monitor.status == .onNextLaunch)
    }
}

/// The store side of BUG-38: real SQLite files in a temporary folder.
@Suite("Local store without iCloud (BUG-38)", .tags(.iCloudSync, .schema))
@MainActor
final class LocalStoreWithoutICloudTests {
    private let directory: URL

    init() {
        directory = URL.temporaryDirectory.appending(path: "LocalStoreWithoutICloudTests-\(UUID().uuidString)",
                                                     directoryHint: .isDirectory)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private var location: StoreLocation { StoreLocation(directory: directory, usesCloudKit: false) }

    /// OFF → ON relies on this: `NSPersistentCloudKitContainer` uploads the changes it finds in
    /// the store's persistent history after its last export. A store opened with `.none` must
    /// still record that history (inserts, updates and deletes), and keep it across a reopen.
    @Test("IO-04 edits made without CloudKit are kept in the store history")
    func localEditsAreInHistory() throws {
        do {
            let container = try Persistence.makeContainer(at: location)
            let context = container.mainContext
            let kept = ListModel(name: "Kept")
            let gone = ListModel(name: "Gone")
            context.insert(kept)
            context.insert(gone)
            try context.save()
            kept.name = "Renamed offline"
            context.delete(gone)
            try context.save()
        }
        let reopened = try Persistence.makeContainer(at: location)
        let transactions = try reopened.mainContext.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
        let changes = transactions.flatMap(\.changes)
        #expect(transactions.count == 2)
        #expect(changes.count { if case .insert = $0 { true } else { false } } == 2)
        #expect(changes.count { if case .update = $0 { true } else { false } } == 1)
        #expect(changes.count { if case .delete = $0 { true } else { false } } == 1)
        #expect(try reopened.mainContext.fetch(FetchDescriptor<ListModel>()).map(\.name) == ["Renamed offline"])
    }

    @Test("IO-07 Delete removes the store and its pictures; the next open is empty, with no history")
    func destroyStore() throws {
        do {
            let container = try Persistence.makeContainer(at: location)
            container.mainContext.insert(ListModel(name: "Mine"))
            try container.mainContext.save()
        }
        let externalData = directory.appending(path: ".Planner_SUPPORT/_EXTERNAL_DATA", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: externalData, withIntermediateDirectories: true)
        try Data("picture".utf8).write(to: externalData.appending(path: "ABC"))

        try Persistence.destroyStore(at: location)

        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: ".Planner_SUPPORT").path))
        let reopened = try Persistence.makeContainer(at: location)
        #expect(try reopened.mainContext.fetch(FetchDescriptor<ListModel>()).isEmpty)
        // No deletions in the history: nothing that a later CloudKit launch could upload.
        let changes = try reopened.mainContext.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).flatMap(\.changes)
        #expect(changes.isEmpty)
    }

    @Test("IO-07 Delete without a store file does nothing")
    func destroyMissingStore() throws {
        try Persistence.destroyStore(at: location)
        #expect(!FileManager.default.fileExists(atPath: location.storeURL.path))
    }
}
