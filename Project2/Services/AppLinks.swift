//
//  AppLinks.swift
//  Project2
//
//  Spec 13 R-08 / AS-12 (and 07 SC-12): the one place for the URLs that Settings → About
//  opens. Change a page's address here, nowhere else.
//

import Foundation

enum AppLinks {
    /// The numeric Apple ID of the app (App Store Connect → App Information → Apple ID).
    /// `nil` until the App Store Connect record exists: while it is `nil` (or not a number)
    /// Settings shows no "Rate on App Store" row.
    static let appStoreID: String? = nil

    // Literal https addresses, checked by AppLinksTests: the force unwrap can't fail at runtime.
    static let privacyPolicy = URL(string: "https://alx-artm.github.io/sumwise-site/privacy/")!
    static let support = URL(string: "https://alx-artm.github.io/sumwise-site/support/")!

    /// The App Store "Write a Review" page, or `nil` without a valid app ID.
    static var writeReview: URL? { writeReviewURL(appStoreID: appStoreID) }

    /// `https://apps.apple.com/app/id<ID>?action=write-review`; `nil` unless the ID is ASCII digits.
    static func writeReviewURL(appStoreID: String?) -> URL? {
        guard let id = appStoreID?.trimmingCharacters(in: .whitespaces),
              !id.isEmpty,
              id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)?action=write-review")
    }
}
