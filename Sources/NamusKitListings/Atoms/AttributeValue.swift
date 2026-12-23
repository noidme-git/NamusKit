import Foundation

/// A listing's value for one of its category's attributes, of the kind the attribute takes
/// (``ListingAttribute/Kind``).
///
/// It's what the owner gave, so it's personal data: code that logs never writes it.
public enum AttributeValue: Sendable, Hashable, Codable {
    /// Text, for a text attribute.
    case text(String)
    /// A number, for a number attribute.
    case number(Decimal)
    /// An amount in a currency, an ISO 4217 code, for a money attribute.
    case money(Decimal, currencyCode: String)
    /// The identifiers of the options chosen, for a choice attribute.
    case choice(Set<String>)
    /// Yes or no, for a flag attribute.
    case flag(Bool)
    /// A day, as its year, month and day in the Gregorian calendar, for a date attribute.
    case date(DateComponents)
}
