import Foundation

/// What a number is, so the kit writes it and reads it out in the person's locale: a plain number, a year, an amount
/// of money, a percentage, a length, an area, or a number in the app's own unit. A ``FilterFacet``'s range takes one,
/// and ``NumberFormat/Style`` writes its numbers, to show or for VoiceOver to read.
///
/// ```swift
/// .range(1990...2026, step: 1, format: .year)                     // "1990 – 2026", never "1,990"
/// .range(0...5_000, step: 100, format: .area(.squareFeet, usage: .asProvided))
/// Text(48, format: NumberFormat.Style(.unit(symbol: "MP")))       // "48 MP"
/// ```
///
/// Pure value code. It isn't `Codable`: an app keeps its own values.
public enum NumberFormat: Sendable, Hashable {
    /// Plain numbers, grouped as the locale writes them, such as ages or floors: "18–30", "1,200".
    case number
    /// Years: whole numbers, never grouped, in the locale's digits: "1990–2026".
    case year
    /// Amounts of money in a currency, an ISO 4217 code: "₹500–₹2,000".
    ///
    /// A range's bounds, its step and the span chosen are in the currency's main unit: 500 is ₹500, 0.5 is 50 paise.
    /// Give a step of the currency's minor unit or a multiple of it; with no step, a person's span is kept to the
    /// minor unit, ₹2,049.49.
    case currency(code: String)
    /// Fractions shown as percentages: 0.1 reads "10%".
    case percent
    /// Lengths in `unit`, shown in the units the person's locale uses for `usage`: heights in centimetres or in
    /// feet and inches, distances in kilometres or miles.
    case length(UnitLength, usage: MeasurementFormatUnitUsage<UnitLength> = .general)
    /// Areas in `unit`, such as square feet, shown in the units the person's locale uses for `usage`, or in `unit`
    /// itself for `.asProvided`: "1,200 sq ft".
    case area(UnitArea, usage: MeasurementFormatUnitUsage<UnitArea> = .general)
    /// Numbers in the app's own unit, one the system doesn't know, such as a camera's megapixels: grouped as the
    /// locale writes numbers, with `symbol` after them, and read out as written: "48 MP".
    case unit(symbol: String)
}

extension NumberFormat {
    /// Whether its numbers are whole: a year's are. The one owner of the rule, for a range's stored span and the
    /// numbers written.
    var isWhole: Bool {
        if case .year = self { true } else { false }
    }

    /// Whether its digits are written in groups, "1,200": every format's but a year's.
    var groupsDigits: Bool {
        if case .year = self { false } else { true }
    }
}
