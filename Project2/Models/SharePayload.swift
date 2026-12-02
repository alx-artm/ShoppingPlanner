//
//  SharePayload.swift
//  Project2
//
//  What the Share Extension received (spec 06 Part B, SE-01a, SE-02): one web link and,
//  sometimes, a short text from the sharing app. Pure values and rules, shared by the
//  extension and the app (in-app composer for UI tests, unit tests).
//
//  From Safari it also carries what the JavaScript preprocessing collected (`SharePage`).
//

import Foundation

/// A link that can become an item.
struct SharePayload: Equatable, Sendable {
    /// The link as shared, normalized (`ItemLink.normalized`): this is what the item stores.
    let url: URL
    /// Text the sharing app sent next to the link (often the page or product title),
    /// trimmed and at most `maxAppTextLength`; `nil` when there was none or it was the link itself.
    let appText: String?
    /// What Safari's preprocessing script found on the page; `nil` from other apps (B2).
    let page: SharePage?

    init(url: URL, appText: String?, page: SharePage? = nil) {
        self.url = url
        self.appText = appText
        self.page = page
    }

    /// Longer texts are a description or a message, not a name (B.2).
    static let maxAppTextLength = 150

    /// The address stored in `urlString`.
    var urlString: String { url.absoluteString }

    /// The links an existing item of the same product may have (SE-15, owner decision (b)):
    /// the shared link, and the page's canonical URL when it is http(s) on the same registrable
    /// domain ("www.ikea.com" and "m.ikea.com" match, "cdn.example.net" doesn't). Both normalized
    /// like `urlString` (`ItemLink.normalized`).
    var duplicateCandidates: [String] {
        var links = [urlString]
        if let canonical = page?.canonicalURL,
           let canonicalURL = ItemLink.url(from: canonical.absoluteString),
           let canonicalHost = canonicalURL.host(), let sharedHost = url.host(),
           ShareTitle.registrableDomain(of: canonicalHost) == ShareTitle.registrableDomain(of: sharedHost) {
            let link = ItemLink.normalized(canonicalURL.absoluteString)
            if !links.contains(link) { links.append(link) }
        }
        return links
    }

    /// "ikea.com": shown on the card and the last-resort name.
    var host: String {
        ItemLink.displayHost(of: urlString) ?? url.host() ?? urlString
    }
}

/// What the extension shows for an input.
enum ShareInput: Equatable, Sendable {
    /// A web link: the compose screen.
    case link(SharePayload)
    /// Not a web link (`mailto:`, `file://`, no host): "This link can't be added" (B.2).
    case unsupported
    /// Only text, and no http(s) link in it (a note, a message): "No link found" (SE-34).
    case noLink

    /// Reads the attachments of the share request (SE-01a). Without a web link among `urls`
    /// and the page, the first http(s) link written in a text (SE-31): shop apps share "Look
    /// what I found at ZARA: https://…" as `public.plain-text` only. The rest of that text is
    /// then the name candidate (SE-32).
    /// - Parameters:
    ///   - urls: `public.url` items, in the order they came. The activation rule allows only
    ///     one web URL, but a file URL can still come along; the first web link wins.
    ///   - texts: `public.plain-text` items. A text is a name candidate only when it is
    ///     not a link and not longer than `SharePayload.maxAppTextLength`.
    ///   - page: Safari's preprocessing result. Its `document.URL` is the link only when
    ///     the request has no `public.url` (the shared link wins, SE-09).
    static func from(urls: [URL], texts: [String], page: SharePage? = nil) -> ShareInput {
        let candidates = urls + [page?.url].compactMap { $0 }
        if let shared = candidates.lazy.compactMap({ ItemLink.url(from: $0.absoluteString) }).first,
           let url = URL(string: ItemLink.normalized(shared.absoluteString)) {
            return .link(SharePayload(url: url, appText: appText(in: texts, besides: url), page: page))
        }
        // Nothing but text: the link may be inside it (SE-31).
        guard urls.isEmpty, page == nil else { return .unsupported }
        for text in texts {
            let links = ShareLinkText.webLinks(in: text)
            guard let found = links.first,
                  let url = URL(string: ItemLink.normalized(found.url.absoluteString)) else { continue }
            let rest = ShareLinkText.nameCandidate(text, removing: links.map(\.range))
            return .link(SharePayload(url: url, appText: rest ?? appText(in: texts, besides: url)))
        }
        let hasText = texts.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return hasText ? .noLink : .unsupported
    }

    /// The first text that can be a name: not blank, not a link, not containing the link,
    /// at most `SharePayload.maxAppTextLength` (SE-01a (c)).
    private static func appText(in texts: [String], besides url: URL) -> String? {
        texts.lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { text in
                !text.isEmpty && text.count <= SharePayload.maxAppTextLength
                    && ItemLink.url(from: text) == nil
                    && !text.contains(url.absoluteString)
            }
    }
}

/// A web link written inside a shared text (spec 06 Part C, SE-31, SE-32).
enum ShareLinkText {
    /// Punctuation that ends a sentence, not the link: "…html)." → "…html".
    private static let trailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "»", "\"", "'"]

    /// The http(s) links in `text`, in order, that are written with their scheme ("zara.com/abc"
    /// is not taken: a guess, SE-31), checked by `ItemLink.url(from:)`, without trailing
    /// punctuation; `range` is where each is in `text`, punctuation left out. The first is the link.
    static func webLinks(in text: String) -> [(url: URL, range: Range<String.Index>)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        var links: [(url: URL, range: Range<String.Index>)] = []
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches {
            guard let found = Range(match.range, in: text) else { continue }
            var end = found.upperBound
            while end > found.lowerBound, let last = text[found.lowerBound..<end].last,
                  trailingPunctuation.contains(last),
                  // A ")" closes a "(" of the link itself (Wikipedia-style paths) and stays.
                  !(last == ")" && text[found.lowerBound..<end].contains("(")) {
                end = text.index(before: end)
            }
            let written = String(text[found.lowerBound..<end])
            let lowercased = written.lowercased()
            guard lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://"),
                  let url = ItemLink.url(from: written) else { continue }
            links.append((url, found.lowerBound..<end))
        }
        return links
    }

    /// Separators and punctuation left at the ends once the link is gone
    /// ("Sofa – https://…" → "Sofa", "Lamp (https://…)." → "Lamp").
    private static let edgeSeparators: Set<Character> = [":", "-", "–", "—", "|", ".", ",", ";"]

    /// The text without its links (and the empty brackets around them), whitespace collapsed,
    /// separators trimmed at both ends; `nil` when nothing is left or it is longer than
    /// `SharePayload.maxAppTextLength` (SE-32).
    static func nameCandidate(_ text: String, removing ranges: [Range<String.Index>]) -> String? {
        var rest = text
        // From the end, so the earlier ranges stay valid.
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            rest.replaceSubrange(range, with: " ")
        }
        var name = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for empty in ["( )", "()", "[ ]", "[]"] { name = name.replacingOccurrences(of: empty, with: " ") }
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = name.last, edgeSeparators.contains(last) || last == " " { name.removeLast() }
        while let first = name.first, edgeSeparators.contains(first) || first == " " { name.removeFirst() }
        guard !name.isEmpty, name.count <= SharePayload.maxAppTextLength else { return nil }
        return name
    }
}

/// Cleans a page title into an item name (SE-02).
enum ShareTitle {
    /// The longest name the extension suggests.
    static let maxLength = 150

    /// Separators sites put between the product and the site name.
    private static let separators = [" - ", " – ", " — ", " | ", " · ", ": "]

    /// Trims, joins lines and repeated spaces, drops a site name prefix or suffix that matches
    /// the domain label ("KIVIK sofa - IKEA" + ikea.com → "KIVIK sofa";
    /// "Amazon.com: AirPods Pro" + amazon.com → "AirPods Pro"), and keeps at most 150 characters.
    /// `nil` when nothing is left: the caller falls back to the host.
    static func clean(_ raw: String?, host: String) -> String? {
        guard let raw else { return nil }
        var title = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !title.isEmpty else { return nil }

        let site = siteLabel(of: host)
        if !site.isEmpty {
            for separator in separators {
                // Suffix: "Product - IKEA".
                if let range = title.range(of: separator, options: .backwards),
                   matchesSite(title[range.upperBound...], site: site) {
                    let rest = title[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                    if !rest.isEmpty { title = rest; break }
                }
                // Prefix: "Amazon.com: Product".
                if let range = title.range(of: separator),
                   matchesSite(title[..<range.lowerBound], site: site) {
                    let rest = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !rest.isEmpty { title = rest; break }
                }
            }
        }
        let limited = String(title.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        return limited.isEmpty ? nil : limited
    }

    /// Second-level public suffixes like co.uk, com.au: the site label is the one before them.
    private static let secondLevelSuffixes: Set<String> = ["co", "com", "net", "org", "gov", "ac", "edu"]

    /// "www.ikea.com" → "ikea", "amazon.co.uk" → "amazon", "m.ozon.ru" → "ozon".
    static func siteLabel(of host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return labels.first ?? "" }
        if labels.count >= 3, secondLevelSuffixes.contains(labels[labels.count - 2]) {
            return labels[labels.count - 3]
        }
        return labels[labels.count - 2]
    }

    /// The registrable domain: "www.ikea.com" → "ikea.com", "shop.amazon.co.uk" → "amazon.co.uk".
    /// A simplified public-suffix rule (same as `siteLabel`), enough to tell a shop's own
    /// subdomains from a foreign host.
    static func registrableDomain(of host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        let count = labels.count >= 3 && secondLevelSuffixes.contains(labels[labels.count - 2]) ? 3 : 2
        return labels.suffix(count).joined(separator: ".")
    }

    /// "IKEA", "Amazon.com", "ikea.com" match the label "ikea"/"amazon"; "Shop" does not.
    private static func matchesSite(_ part: Substring, site: String) -> Bool {
        let words = part.trimmingCharacters(in: .whitespaces).lowercased()
        guard !words.isEmpty else { return false }
        let stripped = words.hasPrefix("www.") ? String(words.dropFirst(4)) : words
        return stripped == site || stripped.hasPrefix(site + ".")
    }
}
