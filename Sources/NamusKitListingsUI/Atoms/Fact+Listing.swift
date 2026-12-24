import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension Fact {
    /// A listing's value for `attribute` as a fact on its page: labelled with the attribute's name as the backend gives
    /// it, the value written in the reader's locale; nil without a value, or with one of another kind than the
    /// attribute takes.
    ///
    /// - **Text:** as the owner wrote it.
    /// - **A number:** as its measure says, through ``NumberFormat/Style``: a year never grouped, "2015"; a length
    ///   "56 cm"; the backend's own unit after the number, "48 MP". VoiceOver reads its spoken form, a unit by its
    ///   name: "56 centimeters".
    /// - **Money:** as every price is written, and read with the currency's name: "150 euros".
    /// - **A choice:** the options' names, listed: "Black, Red".
    /// - **A flag:** `yes` or `no`.
    /// - **A day:** its day, month and year.
    ///
    /// A choice's options are its listed ones, or those given for one whose options load; an option the fact doesn't
    /// know is left out, and a choice with none it knows has no fact.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - attribute: The attribute.
    ///   - value: The listing's value for it.
    ///   - options: The options a choice whose options load was offered; nil for the attribute's listed ones.
    ///   - yes: The app's word for a flag that's on, such as "Yes".
    ///   - no: The app's word for a flag that's off, such as "No".
    public init?(
        _ attribute: ListingAttribute,
        value: AttributeValue?,
        options: [ListingAttribute.Option]? = nil,
        yes yesWords: Text,
        no noWords: Text
    ) {
        guard let value,
              let shown = Self.shown(value, of: attribute, options: options, yes: yesWords, no: noWords) else {
            return nil
        }
        self.init(id: attribute.key.rawValue, label: Text(verbatim: attribute.title), value: .shown(shown))
    }

    /// `value` written as `attribute`'s kind says; nil for a value of another kind, or a choice of no known option.
    private static func shown(
        _ value: AttributeValue,
        of attribute: ListingAttribute,
        options: [ListingAttribute.Option]?,
        yes yesWords: Text,
        no noWords: Text
    ) -> Text? {
        switch (attribute.kind, value) {
        case (.text, .text(let text)):
            return Text(verbatim: text)
        case (.number(_, _, let measure), .number(let number)):
            return spoken(number, NumberFormat.Style(NumberFormat(measure)))
        case (.money, .money(let amount, let currencyCode)):
            return spoken(amount, NumberFormat.Style(.currency(code: currencyCode)))
        case (.choice(let choice), .choice(let ids)):
            var listed: [ListingAttribute.Option] = []
            if case .listed(let options) = choice.options {
                listed = options
            }
            let titles = (options ?? listed).filter { ids.contains($0.id) }.map(\.title)
            guard !titles.isEmpty else { return nil }
            return Text(titles, format: .list(type: .and, width: .narrow))
        case (.flag, .flag(let isOn)):
            return isOn ? yesWords : noWords
        case (.date, .date(let components)):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            guard let day = calendar.date(from: components) else { return nil }
            var style = Date.FormatStyle.dateTime.day().month().year()
            style.calendar = calendar
            style.timeZone = .gmt
            return Text(day, format: style)
        default:
            return nil
        }
    }

    /// `number` written in `style`, which VoiceOver reads in its spoken form: units and currencies by their names.
    private static func spoken(_ number: Decimal, _ style: NumberFormat.Style) -> Text {
        let value = Double(truncating: number as NSNumber)
        return Text(value, format: style).accessibilityLabel(Text(value, format: style.spoken))
    }
}
