//
//  DemoProductPage.swift
//  Project2
//
//  App Store screenshot S3 only (spec 13 §5.2, `-UITestsShareComposer demo`): a made-up shop's
//  product page behind the Share composer, as Safari would show it. XCUITest can't drive
//  Safari's share sheet reliably, so the composer runs in the app (B.5) over this page.
//  Never shown in a normal launch.
//

import SwiftUI
import UIKit

/// The product shared in S3, in the launch language, $189 in both (no roubles in the store media,
/// like `DemoData`). No real brand: `nordhome.shop` is made up.
struct DemoProduct {
    let url: String
    let name: String
    let category: String
    let price: Decimal
    let currencyCode: String
    let picture: DemoData.Picture = .sideTable

    var host: String { URL(string: url)?.host() ?? url }

    static func forLanguage(_ language: DemoData.Language) -> DemoProduct {
        switch language {
        case .en:
            DemoProduct(url: "https://nordhome.shop/p/oak-side-table", name: "Oak side table",
                        category: "Living room · Side tables", price: 189, currencyCode: "USD")
        case .ru:
            DemoProduct(url: "https://nordhome.shop/p/oak-side-table", name: "Приставной столик из дуба",
                        category: "Гостиная · Столики", price: 189, currencyCode: "USD")
        }
    }

    static var current: DemoProduct { forLanguage(.forLaunch()) }

    /// What Safari would hand the extension on this page: og:title, og:image and a JSON-LD
    /// price in the list's currency, so the composer prefills it (SE-07).
    var shareInput: ShareInput {
        let price = NSDecimalNumber(decimal: price).stringValue
        let page = SharePage(results: [
            SharePage.Key.url: url,
            SharePage.Key.title: "\(name) – nordhome",
            SharePage.Key.ogTitle: name,
            SharePage.Key.ogImage: "https://\(host)/images/\(picture.rawValue).jpg",
            SharePage.Key.jsonLD: [#"{"@context":"https://schema.org","@type":"Product","name":"\#(name)","offers":{"@type":"Offer","price":"\#(price)","priceCurrency":"\#(currencyCode)"}}"#],
        ])
        return ShareInput.from(urls: [URL(string: url)!], texts: [name], page: page)
    }

    /// The picture from `-UITestsDemoPictures`, or `nil` without it.
    var pictureData: Data? {
        guard let directory = LaunchConfiguration.demoPicturesDirectory else { return nil }
        return try? Data(contentsOf: directory.appending(path: "\(picture.rawValue).png"))
    }
}

/// The composer's picture of S3: the demo product's illustration, without the network.
struct DemoShareImageLoader: ShareImageLoading {
    func thumbnail(for url: URL) async -> Data? {
        DemoProduct.current.pictureData.flatMap(LinkThumbnail.jpegData(from:))
    }
}

/// A shop's product page with the Share composer over its lower part, as Safari shows the
/// extension. Drawn in place rather than as a sheet: a sheet stopped at this height is
/// see-through glass on iOS 26+, and an opaque background for it crashed SwiftUI (iOS 27.2).
struct DemoProductPage<Composer: View>: View {
    let product: DemoProduct
    @ViewBuilder let composer: Composer

    /// The composer's share of the screen height: the address, picture and name stay in sight.
    static var composerHeightFraction: CGFloat { 0.66 }

    var body: some View {
        page
            .overlay(Color.black.opacity(0.12).ignoresSafeArea())
            .overlay(alignment: .bottom) {
                composer
                    .background(Color(uiColor: .systemGroupedBackground))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 38, topTrailingRadius: 38, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 24, y: -4)
                    .containerRelativeFrame(.vertical) { height, _ in height * Self.composerHeightFraction }
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            addressBar
            shopHeader
            picture
            VStack(alignment: .leading, spacing: 8) {
                Text(product.category)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(product.name)
                    .font(.title2.weight(.semibold))
                Text(product.price, format: .currency(code: product.currencyCode).precision(.fractionLength(0)))
                    .font(.title3.weight(.bold))
            }
            .padding(20)
            Spacer(minLength: 0)
        }
        .background(Color.white.ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .accessibilityIdentifier("demo.productPage")
    }
    private var addressBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "textformat.size")
            Spacer()
            Text(product.host)
                .font(.subheadline.weight(.medium))
            Spacer()
            Image(systemName: "arrow.clockwise")
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Color(white: 0.94), in: .capsule)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color(white: 0.98))
    }

    private var shopHeader: some View {
        HStack {
            Image(systemName: "line.3.horizontal")
            Spacer()
            Text(verbatim: "nordhome")
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .kerning(1)
            Spacer()
            Image(systemName: "bag")
        }
        .font(.title3)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var picture: some View {
        if let data = product.pictureData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(4 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
        } else {
            Color(white: 0.92).aspectRatio(4 / 3, contentMode: .fit)
        }
    }
}
