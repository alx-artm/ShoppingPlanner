//
//  MoneyFormat.swift
//  Project2
//
//  The single way to turn an amount into text (spec 07 SC-08/SC-09, 09 L10N-05).
//
//  Every amount on screen goes through here, so all of them look the same:
//  currency symbol, grouping and decimal separators of the locale, and the
//  number of fraction digits of the currency (JPY 0, EUR 2). Rounding happens
//  only here, at display time; `BudgetCalculator` never rounds (DM-25).
//
//  Whole amounts drop their fraction digits (owner decision 2026-12-01):
//  "$85" but "$85.50", "478 000 ₽" but "85,50 ₽". "Whole" is decided after
//  rounding to the currency's minor unit, so 9.999 USD shows as "$10".
//  Editable fields keep the full form (`fullString`), so typing stays the same.
//
//  Ties round half-up, away from zero ("¥2.5 → ¥3"), like people round by hand.
//  ICU's default would be half-even ("banker's rounding", ¥2.5 → ¥2), which
//  looks like a bug in a shopping app (owner decision after the M2 review).
//

import Foundation

enum MoneyFormat {
    /// The full format style for amounts in `currencyCode`: always the currency's
    /// fraction digits ("$85.00"). For editable fields and parsing; displayed
    /// amounts use `displayStyle(for:currencyCode:locale:)`.
    ///
    /// - Parameter locale: decides separators and symbol placement, not the currency.
    ///   Views pass `@Environment(\.locale)`; tests pass a fixed locale.
    static func style(currencyCode: String, locale: Locale = .autoupdatingCurrent) -> Decimal.FormatStyle.Currency {
        Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
            .rounded(rule: .toNearestOrAwayFromZero)
    }

    /// The style a displayed `amount` uses: no fraction digits when the amount is
    /// whole at the currency's precision ("$85", "$10" for 9.999), the full style otherwise.
    static func displayStyle(for amount: Decimal, currencyCode: String,
                             locale: Locale = .autoupdatingCurrent) -> Decimal.FormatStyle.Currency {
        let full = style(currencyCode: currencyCode, locale: locale)
        let digits = CurrencyAffix(currencyCode: currencyCode, locale: locale).fractionDigits
        return isWhole(amount, fractionDigits: digits) ? full.precision(.fractionLength(0)) : full
    }

    /// `1234.5` + `"EUR"` → `"€1,234.50"` in en_US, `"1 234,50 €"` in ru_RU;
    /// `85` + `"USD"` → `"$85"` (whole amounts show no fraction digits).
    static func string(_ amount: Decimal, currencyCode: String, locale: Locale = .autoupdatingCurrent) -> String {
        amount.formatted(displayStyle(for: amount, currencyCode: currencyCode, locale: locale))
    }

    /// Always with the currency's fraction digits: `85` → `"$85.00"`.
    /// For editable amount fields, whose text must not change shape while typing.
    static func fullString(_ amount: Decimal, currencyCode: String, locale: Locale = .autoupdatingCurrent) -> String {
        amount.formatted(style(currencyCode: currencyCode, locale: locale))
    }

    /// Whether `amount` has no fraction left after rounding half away from zero
    /// to `fractionDigits` (the currency's minor unit): 85, 85.00, 9.999 (USD) are whole.
    static func isWhole(_ amount: Decimal, fractionDigits: Int) -> Bool {
        let rounded = MoneyInput.rounded(amount, fractionDigits: fractionDigits)
        return rounded == MoneyInput.rounded(rounded, fractionDigits: 0)
    }

    /// Without fraction digits, for compact places like a Home tile (spec 02 HM-29):
    /// `160.99` → `"€160"` with `.down`, `15.01` → `"€16"` with `.up`.
    static func wholeString(_ amount: Decimal, currencyCode: String, locale: Locale = .autoupdatingCurrent,
                            rounding rule: FloatingPointRoundingRule) -> String {
        amount.formatted(
            Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
                .precision(.fractionLength(0))
                .rounded(rule: rule)
        )
    }
}
