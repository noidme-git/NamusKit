import Foundation
import NamusKitListings

/// The text forms a listing's values take in its event's tags, written and read strictly, so one value has one
/// spelling: seconds since 1970 in digits, decimals with a point and no exponent, days as `YYYY-MM-DD` in the
/// Gregorian calendar, flags as `true` and `false`.
///
/// Pure value code: it doesn't log.
enum TagText {
    // MARK: Dates and numbers

    /// `date` in whole seconds since 1970, rounded down; 0 for an earlier one.
    static func seconds(_ date: Date) -> String {
        String(Int(max(date.timeIntervalSince1970, 0).rounded(.down)))
    }

    /// The date `text` gives in whole seconds since 1970; nil unless it's only digits, 1 to 15 of them.
    static func date(seconds text: String) -> Date? {
        guard (1...15).contains(text.utf8.count), text.utf8.allSatisfy({ (0x30...0x39).contains($0) }),
              let seconds = Int(text) else {
            return nil
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    /// `value` with a point before its fraction and no exponent, such as "12.5".
    static func decimal(_ value: Decimal) -> String {
        value.description
    }

    /// The decimal `text` spells: an optional minus, digits, and an optional point and digits; nil for any other text.
    static func decimal(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /-?[0-9]{1,30}(\.[0-9]{1,30})?/) != nil else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// The day `components` names as `YYYY-MM-DD`; nil unless it has a year, a month and a day.
    static func day(_ components: DateComponents) -> String? {
        guard let year = components.year, let month = components.month, let day = components.day,
              (1...9_999).contains(year) else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The year, month and day `text` names as `YYYY-MM-DD`; nil unless it's a day of the Gregorian calendar.
    static func day(_ text: String) -> DateComponents? {
        guard let match = text.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/),
              let year = Int(match.output.1), let month = Int(match.output.2), let day = Int(match.output.3) else {
            return nil
        }
        let checked = DateComponents(calendar: Calendar(identifier: .gregorian), year: year, month: month, day: day)
        return checked.isValidDate ? DateComponents(year: year, month: month, day: day) : nil
    }

    // MARK: Attributes

    /// The values of the `spec` tags that carry `value`, after the attribute's key: one tag's for each value but a
    /// choice, which has one tag for each option chosen, in order. None for a day without a year, month and day.
    static func values(of value: AttributeValue) -> [[String]] {
        switch value {
        case .text(let text): [[text]]
        case .number(let number): [[decimal(number)]]
        case .money(let amount, let currencyCode): [[decimal(amount), currencyCode]]
        case .choice(let options): options.sorted().map { [$0] }
        case .flag(let isOn): [[isOn ? "true" : "false"]]
        case .date(let components): day(components).map { [[$0]] } ?? []
        }
    }

    /// The value of the kind `kind` that `spec` tags' values carry, after the attribute's key; nil when they don't
    /// carry one.
    static func value(_ values: [[String]], as kind: ListingAttribute.Kind) -> AttributeValue? {
        guard let first = values.first, let text = first.first else { return nil }
        switch kind {
        case .text:
            return .text(text)
        case .number:
            return decimal(text).map(AttributeValue.number)
        case .money:
            guard let amount = decimal(text), first.count > 1, !first[1].isEmpty else { return nil }
            return .money(amount, currencyCode: first[1])
        case .choice:
            return .choice(Set(values.compactMap(\.first)))
        case .flag:
            return text == "true" ? .flag(true) : text == "false" ? .flag(false) : nil
        case .date:
            return day(text).map(AttributeValue.date)
        }
    }
}
