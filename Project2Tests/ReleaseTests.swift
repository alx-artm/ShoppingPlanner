//
//  ReleaseTests.swift
//  Project2Tests
//
//  Spec 13 (App Store release), phase 1:
//  - AppLinks (R-08, AS-12): every About URL is https on the expected host, and the
//    "Write a Review" URL needs a numeric app ID.
//  - The built bundles (R-05, R-06, R-12, R-13; AS-10, AS-11, AS-13, AS-14): the tests run
//    inside Project2.app, so `Bundle.main` is the built app and the Share Extension sits in
//    its PlugIns folder. They read the final Info.plist and privacy manifest of both.
//

import Foundation
import Testing
@testable import Project2

extension Tag {
    /// App Store release settings (spec 13, AS-xx).
    @Tag static var release: Self
}

@Suite("AppLinks", .tags(.release, .settings))
struct AppLinksTests {
    @Test("Privacy Policy and Support are https pages of the app's site (AS-12)",
          arguments: [AppLinks.privacyPolicy, AppLinks.support])
    func sitePages(url: URL) {
        #expect(url.scheme == "https")
        #expect(url.host() == "alx-artm.github.io")
        #expect(url.path().hasPrefix("/sumwise-site/"))
    }

    @Test("The two pages are different")
    func pagesDiffer() {
        #expect(AppLinks.privacyPolicy != AppLinks.support)
    }

    @Test("A numeric app ID gives the App Store review page (AS-12)")
    func writeReviewURL() throws {
        let url = try #require(AppLinks.writeReviewURL(appStoreID: "1234567890"))
        #expect(url.absoluteString == "https://apps.apple.com/app/id1234567890?action=write-review")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items == [URLQueryItem(name: "action", value: "write-review")])
    }

    @Test("No URL without a valid app ID, so the Rate row stays hidden",
          arguments: [nil, "", "  ", "id123", "12 34", "١٢٣", "123abc"] as [String?])
    func noWriteReviewURL(appStoreID: String?) {
        #expect(AppLinks.writeReviewURL(appStoreID: appStoreID) == nil)
    }

    @Test("A set app ID is valid: a typo can't hide the Rate row silently")
    func configuredAppID() {
        if AppLinks.appStoreID != nil {
            #expect(AppLinks.writeReview != nil)
        }
    }
}

@Suite("Built bundles", .tags(.release))
struct BuiltBundleTests {
    private var app: Bundle { .main }

    private func shareExtension() throws -> Bundle {
        let plugIns = try #require(app.builtInPlugInsURL)
        return try #require(Bundle(url: plugIns.appending(path: "ShareExtension.appex")))
    }

    private func info(_ bundle: Bundle) -> [String: Any] { bundle.infoDictionary ?? [:] }

    @Test("Display name is Sumwise under the icon and in the share sheet (AS-10)")
    func displayName() throws {
        #expect(info(app)["CFBundleDisplayName"] as? String == "Sumwise")
        #expect(info(try shareExtension())["CFBundleDisplayName"] as? String == "Sumwise")
    }

    @Test("Both declare only exempt encryption (AS-11)")
    func exportCompliance() throws {
        #expect(info(app)["ITSAppUsesNonExemptEncryption"] as? Bool == false)
        #expect(info(try shareExtension())["ITSAppUsesNonExemptEncryption"] as? Bool == false)
    }

    @Test("The extension has the app's version and build (AS-14)")
    func versionsMatch() throws {
        let appInfo = info(app)
        let extensionInfo = info(try shareExtension())
        // A release version, not a fixed number: a release commit only bumps the project
        // settings (lesson 38), it must not need a test edit too.
        let version = try #require(appInfo["CFBundleShortVersionString"] as? String)
        #expect(version.wholeMatch(of: /\d+\.\d+(\.\d+)?/) != nil, "\(version)")
        for key in ["CFBundleShortVersionString", "CFBundleVersion"] {
            let appValue = try #require(appInfo[key] as? String)
            #expect(extensionInfo[key] as? String == appValue, "\(key)")
        }
    }

    @Test("Privacy manifests: no tracking, no collected data, only UserDefaults (AS-13)")
    func privacyManifests() throws {
        for bundle in [app, try shareExtension()] {
            let url = try #require(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
                                   "\(bundle.bundlePath)")
            let plist = try #require(
                try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
                    as? [String: Any])
            #expect(plist["NSPrivacyTracking"] as? Bool == false)
            #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
            let apiTypes = (plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? [])
                .compactMap { $0["NSPrivacyAccessedAPIType"] as? String }
            #expect(apiTypes == ["NSPrivacyAccessedAPICategoryUserDefaults"])
        }
    }
}
