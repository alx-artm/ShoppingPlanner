//
//  DemoData.swift
//  Project2
//
//  `-UITests -UITestsDemoData`: the App Store screenshot data (spec 13 §5.4), in English or
//  Russian. Test-only, like `SeedData`; a normal launch never reads it.
//

import Foundation
import SwiftData

/// The lists of the App Store screenshots (spec 13 §5.4). Prices are written in US dollars; the
/// Russian set multiplies them by 100 (round roubles, no kopecks), except the trip, which is in
/// euros in both languages.
///
/// | List (Home order)  | Pinned | Currency, budget        | State                                        |
/// |--------------------|--------|-------------------------|----------------------------------------------|
/// | Family Gifts       | yes    | USD 600 / RUB 60 000    | 542 planned, 229 bought (42 %), 58 to spare  |
/// | Kitchen Renovation | yes    | USD 4,500 / RUB 450 000 | 4,780 planned: 280 over; 1,390 bought (29 %); 3 ★; 4 links |
/// | Trip to Lisbon     | yes    | EUR 1,800 (both)        | 1,710 planned, 1,100 bought (64 %)           |
/// | Weekly Groceries   | no     | USD 120 / RUB 12 000    | 9 items, Milk not bought                     |
/// | Moving             | no     | —                       | the Moving template's 4 groups + Kitchen     |
/// | Back to School     | no     | USD 300 / RUB 30 000    |                                              |
/// | Birthday Party     | —      | USD                     | archived, so Home shows the Archive row      |
///
/// Search "milk" / «молок» (spec 18 §2.3, S4 and video B) finds Milk, Oat milk, Milk frother and,
/// in the archive, Coconut milk. The names are evergreen: no holiday wording (spec 18 SM-03).
///
/// No real brands: hosts are made up (`nordhome.shop`, `lumenlights.store`, ...), pictures are
/// our own illustrations (`AppStore/demo-pictures`), handed over by the UI test.
enum DemoData {
    enum Language: String, Sendable {
        case en, ru

        /// Russian when the app runs in Russian (`-AppleLanguages (ru)`), English otherwise.
        static func forLaunch(preferredLocalizations: [String] = Bundle.main.preferredLocalizations) -> Language {
            preferredLocalizations.first?.hasPrefix("ru") == true ? .ru : .en
        }
    }

    /// Fixed identifiers, so the Share composer of S3 can preselect Kitchen Renovation → Furniture.
    static let renovationListID = UUID(uuidString: "D3E00000-0000-4000-8000-000000000002")!
    static let furnitureGroupID = UUID(uuidString: "D3E00000-0000-4000-8000-000000000102")!

    /// The picture names (`<name>.png` in the UI test bundle's `DemoPictures`).
    enum Picture: String, CaseIterable, Sendable {
        case sideTable = "side-table"
        case velvetSofa = "velvet-sofa"
        case barStool = "bar-stool"
        case pendantLamp = "pendant-lamp"
        case cooktop
        case cashmereScarf = "cashmere-scarf"
        case earbuds
        case buildingBlocks = "building-blocks"
        case daypack
    }

    struct Lists {
        let gifts: ListModel
        let renovation: ListModel
        let trip: ListModel
        let groceries: ListModel
        let moving: ListModel
        let school: ListModel
        let birthday: ListModel

        var all: [ListModel] { [gifts, renovation, trip, groceries, moving, school, birthday] }
    }

    /// A link with its stored preview, as if the app had fetched it.
    struct Link {
        let url: String
        let title: String
        let picture: Picture?
    }

    /// One item: `price` in US dollars (converted for the Russian set), or in the list's own
    /// currency when the list has `fixedCurrency`.
    struct Item {
        let name: String
        var price: Decimal?
        var quantity = 1
        var bought = false
        var mustHave = false
        var link: Link?
    }

    /// An exact amount from cents (a `Decimal` float literal goes through `Double`).
    static func cents(_ value: Int) -> Decimal {
        Decimal(value) / 100
    }

    /// The pictures in `directory` as stored previews (JPEG, ≤ 800 px), by name. Missing files are
    /// skipped: the rows then show the link symbol instead.
    static func loadPictures(from directory: URL) -> [Picture: Data] {
        var pictures: [Picture: Data] = [:]
        for picture in Picture.allCases {
            let file = directory.appending(path: "\(picture.rawValue).png")
            if let data = try? Data(contentsOf: file), let jpeg = LinkThumbnail.jpegData(from: data) {
                pictures[picture] = jpeg
            }
        }
        return pictures
    }

    /// `-UITestsDemoDataOnDisk` (spec 18 DD-6): fills a store that has no lists yet and leaves a
    /// filled one alone, so relaunching the app (after a share, between takes) never doubles the
    /// data. Returns whether it filled the store.
    @MainActor
    @discardableResult
    static func populateIfEmpty(_ context: ModelContext, language: Language,
                                pictures: [Picture: Data] = [:]) throws -> Bool {
        guard try context.fetchCount(FetchDescriptor<ListModel>()) == 0 else { return false }
        try populate(context, language: language, pictures: pictures)
        return true
    }

    /// `-UITestsDemoDataNoArchive`: deletes the archived list, so Home shows no Archive row
    /// (screenshot S1, spec 18 SM-04). Search frames keep it (Coconut milk, S4).
    @MainActor
    static func removeArchived(_ lists: Lists, from context: ModelContext) throws {
        context.delete(lists.birthday)
        try context.save()
    }

    @MainActor
    @discardableResult
    static func populate(_ context: ModelContext, language: Language,
                         pictures: [Picture: Data] = [:]) throws -> Lists {
        let ru = language == .ru
        // Russian amounts: ×100, so $95 becomes 9 500 ₽.
        let localCurrency = ru ? "RUB" : "USD"
        let scale: Decimal = ru ? 100 : 1
        func tr(_ en: String, _ russian: String) -> String { ru ? russian : en }

        var clock = SeedData.baseDate
        func tick() -> Date {
            clock = clock.addingTimeInterval(60)
            return clock
        }

        func makeList(_ name: String, icon: String, color: FavoriteColor, pinned: Bool, sortIndex: Double,
                      currency: String, budget: Decimal?, id: UUID = UUID(), archived: Bool = false) -> ListModel {
            let createdAt = tick()
            let list = ListModel(uuid: id, name: name, iconName: icon, iconKind: .symbol, color: color,
                                 isPinned: pinned, sortIndex: sortIndex, budget: budget, currencyCode: currency,
                                 createdAt: createdAt, archivedAt: archived ? createdAt.addingTimeInterval(86_400) : nil)
            context.insert(list)
            return list
        }

        func addGroup(_ name: String, to list: ListModel, sortIndex: Double, priceScale: Decimal,
                      id: UUID = UUID(), items: [Item]) {
            let group = GroupModel(uuid: id, name: name, sortIndex: sortIndex, createdAt: tick())
            context.insert(group)
            group.list = list
            for (index, entry) in items.enumerated() {
                let createdAt = tick()
                let item = ItemModel(name: entry.name, quantity: entry.quantity,
                                     price: entry.price.map { $0 * priceScale },
                                     isComplete: entry.bought,
                                     completedAt: entry.bought ? createdAt.addingTimeInterval(86_400) : nil,
                                     isMustHave: entry.mustHave, sortIndex: Double(index), createdAt: createdAt)
                context.insert(item)
                item.group = group
                if let link = entry.link, let url = URL(string: link.url) {
                    item.urlString = link.url
                    item.linkTitle = link.title
                    item.linkHost = url.host()
                    item.linkImageData = link.picture.flatMap { pictures[$0] }
                    item.linkFetchedAt = SeedData.baseDate
                }
            }
        }

        // Family Gifts: 542 planned, 229 bought, 58 to spare.
        let gifts = makeList(tr("Family Gifts", "Подарки близким"), icon: "gift", color: .green,
                             pinned: true, sortIndex: 0, currency: localCurrency, budget: 600 * scale)
        addGroup(tr("Mom", "Мама"), to: gifts, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Cashmere scarf", "Кашемировый шарф"), price: 95, bought: true,
                 link: Link(url: "https://softloom.shop/p/cashmere-scarf-camel",
                            title: tr("Cashmere scarf, camel", "Кашемировый шарф, карамель"),
                            picture: .cashmereScarf)),
            Item(name: tr("Perfume", "Духи"), price: 85),
        ])
        addGroup(tr("Dad", "Папа"), to: gifts, sortIndex: 1, priceScale: scale, items: [
            Item(name: tr("Wireless earbuds", "Беспроводные наушники"), price: 149, mustHave: true,
                 link: Link(url: "https://soundnest.store/p/wireless-earbuds",
                            title: tr("Wireless earbuds with charging case", "Беспроводные наушники с кейсом"),
                            picture: .earbuds)),
            Item(name: tr("Book", "Книга"), price: 25),
        ])
        addGroup(tr("Emma", "Аня"), to: gifts, sortIndex: 2, priceScale: scale, items: [
            Item(name: tr("Building blocks set", "Конструктор"), price: 89, bought: true, mustHave: true,
                 link: Link(url: "https://tinybuilders.shop/p/blocks-castle",
                            title: tr("Building blocks set, 640 pieces", "Конструктор, 640 деталей"),
                            picture: .buildingBlocks)),
            Item(name: tr("Board game", "Настольная игра"), price: 45, bought: true),
        ])
        addGroup(tr("Friends", "Друзья"), to: gifts, sortIndex: 3, priceScale: scale, items: [
            Item(name: tr("Candle set", "Набор свечей"), price: 18, quantity: 3),
        ])

        // Kitchen Renovation: 4,780 planned against 4,500 (280 over); must-haves 2,470;
        // 1,390 bought (range hood, tiles, faucet: 29 %), so the hero tile's bar is not empty.
        // "Oak side table" is not here: S3 adds it with the Share composer.
        let renovation = makeList(tr("Kitchen Renovation", "Ремонт кухни"), icon: "paintbrush", color: .blue,
                                  pinned: true, sortIndex: 1, currency: localCurrency, budget: 4_500 * scale,
                                  id: renovationListID)
        addGroup(tr("Appliances", "Техника"), to: renovation, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Induction cooktop", "Индукционная варочная панель"), price: 1_290, mustHave: true,
                 link: Link(url: "https://hearthware.store/p/induction-cooktop-80",
                            title: tr("Induction cooktop, 80 cm", "Индукционная панель, 80 см"),
                            picture: .cooktop)),
            Item(name: tr("Range hood", "Вытяжка"), price: 640, bought: true, mustHave: true),
        ])
        addGroup(tr("Furniture", "Мебель"), to: renovation, sortIndex: 1, priceScale: scale, id: furnitureGroupID, items: [
            Item(name: tr("Velvet sofa", "Бархатный диван"), price: 1_450,
                 link: Link(url: "https://nordhome.shop/p/velvet-sofa-3-seat",
                            title: tr("Velvet sofa, 3-seat, emerald", "Бархатный диван, трёхместный, изумрудный"),
                            picture: .velvetSofa)),
            Item(name: tr("Bar stools", "Барные стулья"), price: 120, quantity: 3,
                 link: Link(url: "https://nordhome.shop/p/oak-bar-stool",
                            title: tr("Oak bar stool", "Барный стул из дуба"), picture: .barStool)),
        ])
        addGroup(tr("Lighting", "Освещение"), to: renovation, sortIndex: 2, priceScale: scale, items: [
            Item(name: tr("Pendant lights", "Подвесные светильники"), price: 145, quantity: 2,
                 link: Link(url: "https://lumenlights.store/p/dome-pendant-sage",
                            title: tr("Dome pendant light, sage", "Подвесной светильник «Купол», шалфей"),
                            picture: .pendantLamp)),
        ])
        addGroup(tr("Materials", "Материалы"), to: renovation, sortIndex: 3, priceScale: scale, items: [
            Item(name: tr("Wall tiles, 12 m²", "Плитка, 12 м²"), price: 45, quantity: 12, bought: true, mustHave: true),
            Item(name: tr("Kitchen faucet", "Смеситель"), price: 210, bought: true),
        ])

        // Trip to Lisbon, in euros in both languages: 1,710 planned, 1,100 bought.
        let trip = makeList(tr("Trip to Lisbon", "Поездка в Лиссабон"), icon: "airplane", color: .mint,
                            pinned: true, sortIndex: 2, currency: "EUR", budget: 1_800)
        addGroup(tr("Tickets", "Билеты"), to: trip, sortIndex: 0, priceScale: 1, items: [
            Item(name: tr("Flights", "Авиабилеты"), price: 240, quantity: 2, bought: true),
            Item(name: tr("Tram pass, 4 days", "Проездной, 4 дня"), price: 30, quantity: 2),
        ])
        addGroup(tr("Accommodation", "Жильё"), to: trip, sortIndex: 1, priceScale: 1, items: [
            Item(name: tr("Apartment, 5 nights", "Апартаменты, 5 ночей"), price: 620, bought: true),
        ])
        addGroup(tr("Gear", "Снаряжение"), to: trip, sortIndex: 2, priceScale: 1, items: [
            // S5 opens this item: in euros in both languages and under 1,000, so the price field
            // ("65.00", no grouping while editing) and the total ("€65") don't look mismatched.
            Item(name: tr("Daypack", "Городской рюкзак"), price: 65,
                 link: Link(url: "https://trailgear.shop/p/city-daypack-20l",
                            title: tr("City daypack, 20 L, olive", "Городской рюкзак, 20 л, оливковый"),
                            picture: .daypack)),
            Item(name: tr("Travel adapter", "Переходник для розеток"), price: 15),
        ])
        addGroup(tr("Food", "Еда"), to: trip, sortIndex: 3, priceScale: 1, items: [
            Item(name: tr("Pastry tasting tour", "Гастротур по кондитерским"), price: 90),
            Item(name: tr("Dinners", "Ужины"), price: 380),
        ])

        let groceries = makeList(tr("Weekly Groceries", "Продукты на неделю"), icon: "cart", color: .orange,
                                 pinned: false, sortIndex: 0, currency: localCurrency, budget: 120 * scale)
        addGroup(tr("This week", "На этой неделе"), to: groceries, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Apples", "Яблоки"), price: cents(450), bought: true),
            Item(name: tr("Oat milk", "Овсяное молоко"), price: cents(320), quantity: 2, bought: true),
            Item(name: tr("Milk", "Молоко"), price: cents(290)),
            Item(name: tr("Bread", "Хлеб"), price: cents(380)),
            Item(name: tr("Eggs", "Яйца"), price: cents(420)),
            Item(name: tr("Chicken", "Курица"), price: cents(1150)),
            Item(name: tr("Pasta", "Паста"), price: cents(240), quantity: 2),
            Item(name: tr("Tomatoes", "Помидоры"), price: cents(360)),
            Item(name: tr("Coffee beans", "Кофе в зёрнах"), price: cents(1290)),
        ])

        let moving = makeList(tr("Moving", "Переезд"), icon: "shippingbox", color: .purple,
                              pinned: false, sortIndex: 1, currency: localCurrency, budget: nil)
        addGroup(tr("Packing", "Упаковка"), to: moving, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Boxes", "Коробки"), price: cents(250), quantity: 20),
            Item(name: tr("Packing tape", "Скотч"), price: 6, quantity: 3),
        ])
        addGroup(tr("Furniture", "Мебель"), to: moving, sortIndex: 1, priceScale: scale, items: [])
        addGroup(tr("Appliances", "Техника"), to: moving, sortIndex: 2, priceScale: scale, items: [])
        addGroup(tr("Services", "Услуги"), to: moving, sortIndex: 3, priceScale: scale, items: [
            Item(name: tr("Movers", "Грузчики"), price: 450),
        ])
        addGroup(tr("Kitchen", "Кухня"), to: moving, sortIndex: 4, priceScale: scale, items: [
            Item(name: tr("Milk frother", "Вспениватель для молока"), price: 35),
        ])

        let school = makeList(tr("Back to School", "Снова в школу"), icon: "backpack", color: .magenta,
                              pinned: false, sortIndex: 2, currency: localCurrency, budget: 300 * scale)
        addGroup(tr("Stationery", "Канцелярия"), to: school, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Backpack", "Рюкзак"), price: 60),
            Item(name: tr("Notebooks", "Тетради"), price: 2, quantity: 10),
            Item(name: tr("Pencil case", "Пенал"), price: 12),
        ])
        addGroup(tr("Clothes", "Одежда"), to: school, sortIndex: 1, priceScale: scale, items: [
            Item(name: tr("Sneakers", "Кроссовки"), price: 55),
        ])

        let birthday = makeList(tr("Birthday Party", "День рождения"), icon: "birthday.cake", color: .magenta,
                                pinned: false, sortIndex: 3, currency: localCurrency, budget: nil, archived: true)
        addGroup(tr("Party", "Праздник"), to: birthday, sortIndex: 0, priceScale: scale, items: [
            Item(name: tr("Cake", "Торт"), price: 40, bought: true),
            Item(name: tr("Balloons", "Шарики"), price: 15, bought: true),
            Item(name: tr("Coconut milk", "Кокосовое молоко"), price: cents(350), bought: true),
        ])

        try context.save()
        return Lists(gifts: gifts, renovation: renovation, trip: trip, groceries: groceries,
                     moving: moving, school: school, birthday: birthday)
    }
}
