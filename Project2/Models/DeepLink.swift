//
//  DeepLink.swift
//  Project2
//
//  `sumwise://` links (spec 14 §10.5, D13 = A). Today only one kind:
//  `sumwise://template/<rawValue>` opens List Info in create mode with that
//  template, the "Open" button of the App Store In-App Event
//  (`sumwise://template/holidayGifts`). The scheme is registered in the app's
//  Info.plist (`CFBundleURLTypes`), not in the Share Extension's.
//

import Foundation

enum DeepLink: Equatable, Sendable {
    /// A new list from this template. Works on any day, also out of the template's season:
    /// the event card can be opened after the window has closed (HT-11).
    case template(ListTemplate)

    static let scheme = "sumwise"

    /// `nil` for anything that is not exactly `sumwise://template/<rawValue>` (HT-11): another
    /// scheme or host, an unknown template, extra path components, a query or a fragment.
    /// Scheme and host ignore case (URLs do); the template's raw value doesn't.
    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == Self.scheme,
              parts.host?.lowercased() == "template",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        let path = parts.path.split(separator: "/")
        guard path.count == 1, let template = ListTemplate(rawValue: String(path[0])) else { return nil }
        self = .template(template)
    }
}
