//
//  ReviewPrompt.swift
//  Project2
//
//  When the app asks for an App Store rating (spec 16 D-12). The system review prompt
//  (`requestReview`) is shown only after a moment of success:
//  - a list becomes fully bought: every item checked, at least 3 items;
//  - a list with at least 3 items is archived.
//  And only if:
//  - the app was first launched at least 3 days ago;
//  - our last prompt was at least 14 days ago (HIG: "at least a week or two");
//  - this app version (`CFBundleShortVersionString`) hasn't prompted yet.
//  Never at launch and never from a button: Settings keeps "Rate on App Store" as a plain link.
//  The system itself also caps the prompt at 3 times in 365 days, and may show nothing.
//
//  - `ReviewMoment` and `ReviewPromptPolicy`: the rules, pure (unit-tested).
//  - `ReviewPromptState`: what is remembered between launches, in UserDefaults (app only).
//  - `ReviewPrompter` (Services): one per process. `PlannerStore` reports the moments; the
//    window (`ContentView`) shows the prompt a moment later, once no sheet or keyboard is up.
//  Also compiled into the Share Extension, because `PlannerStore` reports `ReviewMoment`s;
//  the extension sets no reporter, so it never prompts.
//

import Foundation

/// A moment of success that may be followed by the review prompt.
enum ReviewMoment: Equatable, Sendable {
    /// The last unchecked item of a list was checked.
    case listFullyBought
    /// A list was archived.
    case listArchived

    /// The moment, if any, after an item was checked in a list with `itemCount` items of which
    /// `completedCount` are now checked. An uncheck (`isChecking == false`) is never a moment.
    static func afterToggle(isChecking: Bool, itemCount: Int, completedCount: Int,
                            policy: ReviewPromptPolicy = .init()) -> ReviewMoment? {
        guard isChecking, itemCount >= policy.minimumItemCount, completedCount == itemCount else { return nil }
        return .listFullyBought
    }

    /// The moment, if any, after a list with `itemCount` items was archived.
    static func afterArchive(itemCount: Int, policy: ReviewPromptPolicy = .init()) -> ReviewMoment? {
        itemCount >= policy.minimumItemCount ? .listArchived : nil
    }
}

/// What the rules need to know about earlier launches and prompts.
struct ReviewPromptHistory: Equatable, Sendable {
    /// The first launch of a build that has the review prompt (1.1 or later).
    var firstLaunch: Date?
    var lastPrompt: Date?
    /// `CFBundleShortVersionString` of the version that prompted last.
    var lastPromptVersion: String?
}

/// D-12's conditions. Pure: the clock and the version are passed in.
struct ReviewPromptPolicy: Equatable, Sendable {
    var minimumItemCount = 3
    var minimumDaysSinceFirstLaunch = 3
    var minimumDaysBetweenPrompts = 14

    private static let day: TimeInterval = 24 * 60 * 60

    /// Whether a moment at `now` may show the prompt. Days are counted as 24-hour periods.
    /// No recorded first launch, or a clock earlier than it (the device clock was moved back),
    /// is never enough time.
    func allowsPrompt(history: ReviewPromptHistory, now: Date, appVersion: String) -> Bool {
        guard let firstLaunch = history.firstLaunch,
              now.timeIntervalSince(firstLaunch) >= Double(minimumDaysSinceFirstLaunch) * Self.day
        else { return false }
        if history.lastPromptVersion == appVersion { return false }
        if let lastPrompt = history.lastPrompt,
           now.timeIntervalSince(lastPrompt) < Double(minimumDaysBetweenPrompts) * Self.day {
            return false
        }
        return true
    }
}

/// `ReviewPromptHistory` in UserDefaults. App-only defaults (not the App Group): the Share
/// Extension never prompts.
struct ReviewPromptState {
    static let firstLaunchKey = "reviewPrompt.firstLaunch"
    static let lastPromptKey = "reviewPrompt.lastPrompt"
    static let lastPromptVersionKey = "reviewPrompt.lastPromptVersion"

    let defaults: UserDefaults

    var history: ReviewPromptHistory {
        ReviewPromptHistory(firstLaunch: defaults.object(forKey: Self.firstLaunchKey) as? Date,
                            lastPrompt: defaults.object(forKey: Self.lastPromptKey) as? Date,
                            lastPromptVersion: defaults.string(forKey: Self.lastPromptVersionKey))
    }

    /// Keeps the first launch's date; later launches change nothing.
    func recordLaunch(at now: Date) {
        guard defaults.object(forKey: Self.firstLaunchKey) == nil else { return }
        defaults.set(now, forKey: Self.firstLaunchKey)
    }

    func recordPrompt(at now: Date, appVersion: String) {
        defaults.set(now, forKey: Self.lastPromptKey)
        defaults.set(appVersion, forKey: Self.lastPromptVersionKey)
    }
}
