//
//  ICloudSyncStatus.swift
//  Project2
//
//  What Settings says about iCloud sync (spec 07 SC-10, spec 01 DM-27) and when
//  an empty Home waits for the first iCloud import (DM-28). Pure logic, no
//  CloudKit calls: `ICloudSyncMonitor` feeds it.
//

import CloudKit
import Foundation

enum ICloudSyncStatus: Equatable, Sendable {
    /// The account status hasn't arrived yet.
    case checking
    /// Signed in to iCloud and this build syncs (SC-10 "On").
    case on
    /// Not signed in to iCloud, or iCloud is off for this app.
    case noAccount
    /// Parental controls / device management don't allow iCloud.
    case restricted
    /// Signed in, but iCloud isn't ready (e.g. the account needs verifying).
    case temporarilyUnavailable
    /// CloudKit couldn't tell (an error, or an unknown status).
    case couldNotDetermine
    /// This build has no iCloud (an unsigned CI build, previews, tests): data stays local.
    case offInThisBuild
    /// The account came back while the app runs, but this launch opened the store without
    /// CloudKit (BUG-38, spec 15 IO-12): sync starts at the next launch.
    case onNextLaunch

    /// SC-10: "On" only when the account is available AND this build syncs.
    /// - Parameter storeSyncs: whether this launch opened the store with CloudKit
    ///   (`LaunchDecision`); `false` turns an available account into `.onNextLaunch`.
    init(accountStatus: CKAccountStatus, isSyncActive: Bool, storeSyncs: Bool = true) {
        guard isSyncActive else {
            self = .offInThisBuild
            return
        }
        switch accountStatus {
        case .available: self = storeSyncs ? .on : .onNextLaunch
        case .noAccount: self = .noAccount
        case .restricted: self = .restricted
        case .temporarilyUnavailable: self = .temporarilyUnavailable
        case .couldNotDetermine: self = .couldNotDetermine
        @unknown default: self = .couldNotDetermine
        }
    }

    /// `-UITestsICloudStatus <name>`: the names of `CKAccountStatus` cases.
    static func accountStatus(named name: String) -> CKAccountStatus? {
        switch name {
        case "available": .available
        case "noAccount": .noAccount
        case "restricted": .restricted
        case "temporarilyUnavailable": .temporarilyUnavailable
        case "couldNotDetermine": .couldNotDetermine
        default: nil
        }
    }

    var isOn: Bool { self == .on }

    /// The value of the "iCloud Sync" row.
    var valueText: LocalizedStringResource {
        switch self {
        case .checking: "Checking…"
        case .on: "On"
        case .noAccount, .restricted, .temporarilyUnavailable, .couldNotDetermine, .offInThisBuild, .onNextLaunch: "Off"
        }
    }

    /// The explanation under the row (SC-10 "Off с пояснением").
    var footerText: LocalizedStringResource {
        switch self {
        case .checking, .offInThisBuild:
            "Data stays on this device."
        case .on:
            // BUG-33: no in-app switch; sync is turned off for the app in iOS Settings.
            "Your lists sync to your other devices signed in to the same Apple Account. To turn off sync: Settings → [your name] → iCloud → Sumwise."
        case .noAccount:
            "Sign in to iCloud in the Settings app to sync your lists. Until then, data stays on this device."
        case .restricted:
            "iCloud is restricted on this device, for example by Screen Time. Data stays on this device."
        case .temporarilyUnavailable:
            "iCloud is temporarily unavailable. Your lists are saved on this device and will sync when it's back."
        case .couldNotDetermine:
            "Couldn't check iCloud. Data stays on this device."
        case .onNextLaunch:
            "iCloud is available again. Sync turns on the next time you open Sumwise."
        }
    }

    /// SC-10: an "Off" caused by the account offers a button to the system Settings.
    /// Not for a build without iCloud: Settings can't change that.
    var offersSystemSettings: Bool {
        switch self {
        case .noAccount, .restricted, .temporarilyUnavailable, .couldNotDetermine: true
        case .checking, .on, .offInThisBuild, .onNextLaunch: false
        }
    }
}

/// DM-28: on a new device, an empty Home first looks for lists in iCloud instead of
/// showing the onboarding, for at most `limit` or until the first import finishes.
enum FirstImportWait {
    static let limit: Duration = .seconds(10)

    static func isWaiting(status: ICloudSyncStatus, hasEverImported: Bool,
                          importFinishedThisLaunch: Bool, timedOut: Bool) -> Bool {
        // `.checking`: the account status takes a moment at launch; showing the
        // onboarding first and then "Looking…" would flash.
        guard status == .on || status == .checking else { return false }
        return !hasEverImported && !importFinishedThisLaunch && !timedOut
    }
}

/// What the launch learned about the iCloud account before opening the store (BUG-38, spec 15).
enum ICloudAccount: Equatable, Sendable {
    case available
    /// Signed out, or iCloud turned off for Sumwise: CloudKit can't tell the two apart (spec 15 §3).
    case noAccount
    /// Restricted, or temporarily unavailable (e.g. the account needs verifying).
    case unavailable
    /// The check failed or took too long.
    case unknown

    init(_ status: CKAccountStatus) {
        switch status {
        case .available: self = .available
        case .noAccount: self = .noAccount
        case .restricted, .temporarilyUnavailable: self = .unavailable
        case .couldNotDetermine: self = .unknown
        @unknown default: self = .unknown
        }
    }
}

/// BUG-38 (spec 15): how this launch opens the store.
///
/// `NSPersistentCloudKitContainer` (behind SwiftData's `.automatic`) checks the iCloud account
/// when it sets up the store. If the account is gone (signed out, or iCloud turned off for the
/// app), it treats that as an account change and deletes every row of the store. Opening the
/// same file with `.none` never starts the mirroring, so nothing is deleted. When the same
/// account is back, `.automatic` resumes and exports the history written meanwhile; a different
/// Apple Account is detected by the container itself, which then clears the previous rows.
enum LaunchDecision: Equatable, Sendable {
    /// Open with CloudKit.
    case sync
    /// Open without CloudKit, no question.
    case local
    /// Ask "Keep on this device / Delete from this device" before opening (IO-05).
    case askKeepOrDelete

    /// - Parameters:
    ///   - buildSyncs: this build has iCloud (`StoreLocation.usesCloudKit`).
    ///   - syncedSinceLastAnswer: the store was opened with CloudKit, and the user hasn't
    ///     answered the question since (`SyncLaunchState`).
    static func decide(buildSyncs: Bool, account: ICloudAccount, syncedSinceLastAnswer: Bool) -> LaunchDecision {
        guard buildSyncs else { return .local }
        switch account {
        case .available:
            return .sync
        case .noAccount:
            // Only a store that held an iCloud account's data asks; a store that never synced
            // (or whose question is answered) simply stays local.
            return syncedSinceLastAnswer ? .askKeepOrDelete : .local
        case .unavailable, .unknown:
            // Not a sign-out: never offer to delete, never risk a purge. Sync comes back at a
            // later launch. An unknown account costs one launch without sync, never data.
            return .local
        }
    }
}

/// What a launch remembers for the next one (BUG-38, spec 15 IO-06). App-only defaults.
struct SyncLaunchState {
    static let syncedSinceLastAnswerKey = "iCloudSync.syncedSinceLastAnswer"

    let defaults: UserDefaults

    /// `true` from a launch that opened the store with CloudKit until the user answers
    /// "Keep / Delete". A launch without an answer (the app was closed on the question)
    /// leaves it `true`, so the next launch asks again (owner decision Q2).
    var syncedSinceLastAnswer: Bool {
        get { defaults.bool(forKey: Self.syncedSinceLastAnswerKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.syncedSinceLastAnswerKey) }
    }

    /// Records the decision this launch acts on (not `.askKeepOrDelete`: that waits for the answer).
    func record(_ decision: LaunchDecision) {
        if decision == .sync { syncedSinceLastAnswer = true }
    }

    /// "Keep on this device": the store stays and opens local-only from now on.
    func keptLocalCopy() {
        syncedSinceLastAnswer = false
    }

    /// "Delete from this device", after the store files are gone: forget everything that
    /// pointed into the old store, so the next iCloud import counts as a first one (DM-28
    /// "Looking for your lists in iCloud…") and the Share inbox reads the new history from the start.
    func deletedLocalCopy(resetting keys: [String]) {
        syncedSinceLastAnswer = false
        for key in keys { defaults.removeObject(forKey: key) }
    }
}
