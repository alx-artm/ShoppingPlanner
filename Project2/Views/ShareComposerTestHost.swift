//
//  ShareComposerTestHost.swift
//  Project2
//
//  `-UITests -UITestsShareComposer <scenario>`: the Share Extension's screen in a sheet of the
//  app, on the app's in-memory store (spec 06 B.5). XCUITest can't drive a real share sheet
//  reliably on CI, so the UI tests check this same `ShareRootView`; the extension's own glue
//  (`ShareViewController`) is checked by hand.
//

import SwiftUI

/// What the composer was "shared" in a UI test. Titles come from `StubLinkMetadataFetcher`
/// with `-UITestsLinkPreview stub`.
enum ShareComposerScenario: String {
    /// A link and the sharing app's text "KIVIK 3-seat sofa - Example"; the page title fails.
    case appText
    /// Only `https://slow.example.com/x`: the host first, the title after 2 s (SE-02a).
    case urlOnly
    /// Only `https://veryslow.example.com/x`: the title comes only after the user edits the
    /// name (SE-02a). Not a timer: a slow CI runner took 12+ s from the screen to the first
    /// key, so an 8 s stub delay let the title replace the untouched name first (nightly
    /// run 46996619525).
    case urlOnlyEdit
    /// Safari: og:title "KIVIK 3-seat sofa - IKEA", an og:image (stub picture) and a
    /// JSON-LD price of EUR 449.00 (SE-02, SE-02b, SE-07, B3).
    case safari
    /// Safari on a page without a readable price (no JSON-LD, no price meta tags), like Zara
    /// `/pl/en/`: "Price not found on this page" (spec 14 SE-57).
    case safariNoPrice
    /// Only `https://notitle.example.com/x`, and the stub answers without a title after 1 s,
    /// like the Zara app: "open this page in Safari" (spec 14 SE-60).
    case urlOnlyNoTitle
    /// A shop app's text with a link and no `public.url` (SE-31...SE-33): the name from the
    /// text, then the stub title of `slow.example.com` after 2 s.
    case textWithLink
    /// A text without a link: "No link found" (SE-34).
    case textNoLink
    /// `mailto:`: "This link can't be added".
    case bad
    /// The store can't be opened: "isn't available right now".
    case unavailable
    /// App Store screenshot S3 (spec 13 §5.2), with `-UITestsDemoData`: Safari shares "Oak side
    /// table" from `nordhome.shop` (picture, price in the list currency) over a made-up product
    /// page; Kitchen Renovation → Furniture is preselected.
    case demo

    var input: ShareInput {
        switch self {
        case .appText:
            ShareInput.from(urls: [URL(string: "https://fail.example.com/kivik-sofa")!],
                            texts: ["KIVIK 3-seat sofa - Example"])
        case .urlOnly:
            ShareInput.from(urls: [URL(string: "https://slow.example.com/x")!], texts: [])
        case .urlOnlyEdit:
            ShareInput.from(urls: [URL(string: "https://veryslow.example.com/x")!], texts: [])
        case .safari:
            ShareInput.from(urls: [URL(string: "https://www.ikea.com/us/en/p/kivik-sofa-s39405")!],
                            texts: ["KIVIK 3-seat sofa, Tresund light beige - IKEA"],
                            page: Self.safariPage)
        case .safariNoPrice:
            ShareInput.from(urls: [URL(string: "https://www.zara.com/pl/en/jacket-p08372233.html")!],
                            texts: [], page: Self.safariNoPricePage)
        case .urlOnlyNoTitle:
            ShareInput.from(urls: [URL(string: "https://notitle.example.com/x")!], texts: [])
        case .textWithLink:
            ShareInput.from(urls: [], texts: ["Look what I found: Linen lamp https://slow.example.com/x"])
        case .textNoLink:
            ShareInput.from(urls: [], texts: ["Milk, bread, eggs"])
        case .demo:
            DemoProduct.current.shareInput
        case .bad, .unavailable:
            ShareInput.from(urls: [URL(string: "mailto:shop@example.com")!], texts: [])
        }
    }

    /// What `SharePreprocessing.js` would collect on an IKEA product page.
    private static let safariPage = SharePage(results: [
        SharePage.Key.url: "https://www.ikea.com/us/en/p/kivik-sofa-s39405",
        SharePage.Key.title: "KIVIK 3-seat sofa, Tresund light beige - IKEA",
        SharePage.Key.ogTitle: "KIVIK 3-seat sofa - IKEA",
        SharePage.Key.ogImage: "https://www.ikea.com/images/kivik.jpg",
        SharePage.Key.jsonLD: [#"{"@context":"https://schema.org","@type":"Product","name":"KIVIK","offers":{"@type":"Offer","price":"449.00","priceCurrency":"EUR"}}"#],
    ])

    /// A product page with a title and a picture but no price the script can read.
    private static let safariNoPricePage = SharePage(results: [
        SharePage.Key.url: "https://www.zara.com/pl/en/jacket-p08372233.html",
        SharePage.Key.ogTitle: "Wool blend jacket - ZARA",
        SharePage.Key.ogImage: "https://static.zara.net/photos/jacket.jpg",
    ])

    /// Volatile "last used" list and group: every launch starts without them.
    @MainActor static let defaults: UserDefaults = {
        let suiteName = "ShareDefaults.uiTests"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }()
}

/// Shows the composer once at launch when a UI test asks for it.
struct ShareComposerTestHost: ViewModifier {
    @Environment(PlannerStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var screen: ShareScreen?
    @State private var isPresented = false

    private var isDemo: Bool {
        LaunchConfiguration.shareComposerScenario == ShareComposerScenario.demo.rawValue
    }

    func body(content: Content) -> some View {
        content
            // S3: the composer over a product page, drawn in place (`DemoProductPage`).
            .overlay {
                if isDemo, let screen {
                    DemoProductPage(product: .current) {
                        ShareRootView(screen: screen, onSave: {}, onCancel: {})
                    }
                }
            }
            .onAppear {
                guard screen == nil, let name = LaunchConfiguration.shareComposerScenario,
                      let scenario = ShareComposerScenario(rawValue: name) else { return }
                screen = makeScreen(scenario)
                isPresented = !isDemo
            }
            .sheet(isPresented: $isPresented) {
                if let screen {
                    ShareRootView(screen: screen, onSave: { isPresented = false },
                                  onCancel: { isPresented = false })
                }
            }
    }

    private func makeScreen(_ scenario: ShareComposerScenario) -> ShareScreen {
        if scenario == .unavailable { return .unavailable }
        if scenario.input == .noLink { return .noLink }
        guard case .link(let payload) = scenario.input else { return .unsupported }
        let shareDefaults = ShareDefaults(defaults: ShareComposerScenario.defaults)
        if scenario == .demo {
            shareDefaults.recordSave(listID: DemoData.renovationListID, groupID: DemoData.furnitureGroupID)
        }
        let fetcher = LinkFetcherKind.current.makeFetcher()
        let gate = scenario == .urlOnlyEdit ? TitleAfterEditFetcher(base: fetcher) : nil
        let model = ShareComposerModel(
            payload: payload, store: store, shareDefaults: shareDefaults,
            mainCurrencyCode: settings.mainCurrencyCode,
            titleFetcher: gate ?? fetcher,
            // `urlOnlyEdit` waits for the user, not for a clock; the 5-second rule itself is a
            // unit test (`ShareComposerTests.titleTimeout`).
            titleTimeout: .seconds(60),
            imageLoader: scenario == .demo ? DemoShareImageLoader() : StubShareImageLoader())
        if let gate {
            Task { @MainActor in
                for await edited in Observations({ model.isNameEdited }) where edited { break }
                gate.open()
            }
        }
        return .compose(model)
    }
}

/// `urlOnlyEdit` (SE-02a): holds the page title back until `open()`, called once the user
/// has edited the name, so "a title that comes after typing" doesn't depend on how fast
/// the runner types.
private final class TitleAfterEditFetcher: LinkMetadataFetching {
    private let base: any LinkMetadataFetching
    private let opened: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init(base: any LinkMetadataFetching) {
        self.base = base
        (opened, continuation) = AsyncStream<Void>.makeStream()
    }

    func open() {
        continuation.yield()
        continuation.finish()
    }

    func fetch(_ url: URL) async throws -> LinkPreview {
        for await _ in opened { break }
        try Task.checkCancellation()
        return try await base.fetch(url)
    }
}
