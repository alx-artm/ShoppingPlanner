//
//  ListTemplate.swift
//  Project2
//
//  Quick-start templates (spec 03 LI-12, LI-13). A template only fills a
//  `ListDraft`: name, icon, color and a few empty groups. Names are localized
//  at creation time; after that they are ordinary user strings.
//
//  `holidayGifts` is seasonal (spec 14 §10, D11 = A): the picker offers it only
//  from 15 November to 14 January, first in the list (`available(on:calendar:)`).
//  A deep link opens it on any day (`DeepLink`, HT-11).
//

import Foundation

enum ListTemplate: String, CaseIterable, Identifiable, Sendable {
    /// Seasonal: first in the picker during `holidaySeason`, hidden the rest of the year.
    case holidayGifts
    case roomRenovation
    case moving
    case gifts
    case trip
    case backToSchool

    var id: String { rawValue }

    var name: String {
        switch self {
        case .holidayGifts: String(localized: "Holiday Gifts", comment: "Name of the seasonal list template")
        case .roomRenovation: String(localized: "Room Renovation")
        case .moving: String(localized: "Moving")
        case .gifts: String(localized: "Gifts")
        case .trip: String(localized: "Trip")
        case .backToSchool: String(localized: "Back to School")
        }
    }

    var iconName: String {
        switch self {
        case .holidayGifts: "snowflake"
        case .roomRenovation: "paintbrush"
        case .moving: "shippingbox"
        case .gifts: "gift"
        case .trip: "airplane"
        case .backToSchool: "backpack"
        }
    }

    var color: FavoriteColor {
        switch self {
        case .holidayGifts: .green
        case .roomRenovation: .orange
        case .moving: .purple
        case .gifts: .red
        case .trip: .mint
        case .backToSchool: .green
        }
    }

    /// 3–5 empty groups, in display order.
    var groupNames: [String] {
        switch self {
        case .holidayGifts:
            [String(localized: "Mom", comment: "group name in the Holiday Gifts template"),
             String(localized: "Dad", comment: "group name in the Holiday Gifts template"),
             String(localized: "Kids", comment: "group name in the Holiday Gifts template"),
             String(localized: "Friends"),
             String(localized: "Table & Decor", comment: "group name in the Holiday Gifts template")]
        case .roomRenovation:
            [String(localized: "Furniture"), String(localized: "Materials"),
             String(localized: "Decor"), String(localized: "Lighting")]
        case .moving:
            [String(localized: "Packing"), String(localized: "Furniture"),
             String(localized: "Appliances"), String(localized: "Services")]
        case .gifts:
            [String(localized: "Family"), String(localized: "Friends"), String(localized: "Colleagues")]
        case .trip:
            [String(localized: "Tickets"), String(localized: "Accommodation"),
             String(localized: "Gear"), String(localized: "Food")]
        case .backToSchool:
            [String(localized: "Stationery"), String(localized: "Clothes"),
             String(localized: "Books"), String(localized: "Electronics")]
        }
    }

    // MARK: - Season (spec 14 HT-03, HT-04)

    /// Offered only inside `holidaySeason`; every other template is always offered.
    var isSeasonal: Bool { self == .holidayGifts }

    /// 15 November – 14 January, both days included. Month and day only, no year, so the
    /// template comes back every November without a release (HT-04).
    static let holidaySeason = SeasonWindow(start: .init(month: 11, day: 15),
                                            end: .init(month: 1, day: 14))

    /// The templates the picker offers on `date`, in display order: during the season
    /// `holidayGifts` first, then the five regular ones; otherwise only those five (D11 = A).
    /// `calendar` decides the day and time zone: views pass `.current`, tests a fixed one.
    static func available(on date: Date, calendar: Calendar) -> [ListTemplate] {
        let inSeason = holidaySeason.contains(date, calendar: calendar)
        return allCases.filter { !$0.isSeasonal || inSeason }
    }
}

/// A yearly window of whole days given by month and day, e.g. 15 Nov – 14 Jan. When the
/// start is after the end, the window runs over New Year.
struct SeasonWindow: Equatable, Sendable {
    struct Day: Comparable, Sendable {
        let month: Int
        let day: Int

        static func < (lhs: Day, rhs: Day) -> Bool {
            (lhs.month, lhs.day) < (rhs.month, rhs.day)
        }
    }

    let start: Day
    let end: Day

    /// `true` when the calendar day of `date` is inside the window, both ends included.
    func contains(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return false }
        let today = Day(month: month, day: day)
        return start <= end
            ? start <= today && today <= end
            : today >= start || today <= end
    }
}
