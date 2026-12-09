//
//  ReviewPrompter.swift
//  Project2
//
//  Decides when the App Store review prompt is due (spec 16 D-12). The rules are
//  `ReviewPromptPolicy` (Models/ReviewPrompt.swift); `ContentView` shows the prompt.
//

import Foundation
import Observation

/// Decides when the review prompt is due; `ContentView` shows it (`requestReview`).
@MainActor
@Observable
final class ReviewPrompter {
    /// A moment passed the rules and the prompt hasn't been shown yet. Never carried over to
    /// the next launch, so the prompt can't appear at launch.
    private(set) var isDue = false

    /// SR-80 hook: while `true` a due prompt waits. Home search will set it while the search is
    /// active (a list fully bought by a check-off in search results), so the prompt comes after
    /// the search ends (Cancel / leaving Home), never with the keyboard up. Not set by anyone
    /// yet: the search check-off is not built.
    var isDeferred = false

    /// Due and not deferred: the window may show the prompt once the UI is calm.
    var shouldPrompt: Bool { isDue && !isDeferred }

    @ObservationIgnored private let state: ReviewPromptState
    @ObservationIgnored private let policy: ReviewPromptPolicy
    @ObservationIgnored private let isEnabled: Bool
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let now: () -> Date

    /// - Parameters:
    ///   - isEnabled: `false` in UI tests and the unit test host: never due, nothing recorded.
    ///   - appVersion: `CFBundleShortVersionString`.
    ///   - now: the clock, injectable for tests.
    init(state: ReviewPromptState, policy: ReviewPromptPolicy = .init(), isEnabled: Bool,
         appVersion: String, now: @escaping () -> Date = { .now }) {
        self.state = state
        self.policy = policy
        self.isEnabled = isEnabled
        self.appVersion = appVersion
        self.now = now
        if isEnabled { state.recordLaunch(at: now()) }
    }

    /// The app's prompter: real defaults and version; off under `-UITests` (UI tests never see
    /// the prompt) and in the unit test host.
    static func forLaunch() -> ReviewPrompter {
        let isTest = LaunchConfiguration.isUITesting || LaunchConfiguration.isUnitTestHost
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return ReviewPrompter(state: ReviewPromptState(defaults: .standard), isEnabled: !isTest,
                              appVersion: version)
    }

    /// `PlannerStore` reports a moment of success.
    func note(_ moment: ReviewMoment) {
        guard isEnabled, !isDue,
              policy.allowsPrompt(history: state.history, now: now(), appVersion: appVersion) else { return }
        isDue = true
    }

    /// The prompt was handed to the system (which may still show nothing): remember it.
    func didPrompt() {
        guard isDue else { return }
        isDue = false
        state.recordPrompt(at: now(), appVersion: appVersion)
    }

    /// The UI never calmed down: drop this moment without recording a prompt, so a later
    /// moment can ask.
    func skip() {
        isDue = false
    }
}
