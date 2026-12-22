import Foundation

/// What a category's listings hold: how long the title and details may be, how many photos, the rules for the price
/// and the locality, and the attributes a form asks for, in order.
///
/// The backend sends it with the category. ``ListingSchema/problems(in:today:)`` checks a listing's content against
/// it, so a form shows each problem before the listing is sent.
///
/// ```swift
/// ListingSchema(
///     price: .init(periods: [.month]),
///     requiresLocality: true,
///     attributes: [bedrooms, furnished]
/// )
/// ```
public struct ListingSchema: Sendable, Hashable, Codable {
    /// How long the title may be.
    public var title: TextRule
    /// How long the details may be.
    public var details: TextRule
    /// How many photos a listing has.
    public var photos: ClosedRange<Int>
    /// The rules for the price; nil when the category's listings carry none.
    public var price: PriceRule?
    /// Whether a listing must say where the thing is.
    public var requiresLocality: Bool
    /// The attributes a listing has, in the order a form asks for them.
    public var attributes: [ListingAttribute]

    /// Creates a schema.
    ///
    /// - Parameters:
    ///   - title: How long the title may be; 1 to 100 characters by default.
    ///   - details: How long the details may be; up to 5,000 characters by default.
    ///   - photos: How many photos a listing has; up to 20 by default.
    ///   - price: The rules for the price; nil for listings without one.
    ///   - requiresLocality: Whether a listing must say where the thing is.
    ///   - attributes: The attributes, in the order a form asks for them.
    public init(
        title: TextRule = TextRule(length: 1...100),
        details: TextRule = TextRule(length: 0...5_000),
        photos: ClosedRange<Int> = 0...20,
        price: PriceRule? = PriceRule(),
        requiresLocality: Bool = false,
        attributes: [ListingAttribute] = []
    ) {
        self.title = title
        self.details = details
        self.photos = photos
        self.price = price
        self.requiresLocality = requiresLocality
        self.attributes = attributes
    }

    /// How long a text may be, in characters.
    public struct TextRule: Sendable, Hashable, Codable {
        /// The fewest and most characters: the fewest counted once spaces and line breaks at the ends are trimmed,
        /// the most as written.
        public var length: ClosedRange<Int>

        /// Creates a rule for a text's length.
        ///
        /// - Parameter length: The fewest and most characters.
        public init(length: ClosedRange<Int>) {
            self.length = length
        }
    }

    /// The rules for a listing's price.
    public struct PriceRule: Sendable, Hashable, Codable {
        /// Whether a listing must have a price.
        public var isRequired: Bool
        /// The lowest and highest amounts; nil for any amount from zero.
        public var bounds: ClosedRange<Decimal>?
        /// Whether a price may be a range, as for pay.
        public var allowsRange: Bool
        /// The periods a price may be per, one of which it must name; empty for a price paid once.
        public var periods: [Listing.Pricing.Period]
        /// Whether the owner may say they take offers below the price.
        public var allowsNegotiable: Bool

        /// Creates the rules for a price.
        ///
        /// - Parameters:
        ///   - isRequired: Whether a listing must have one.
        ///   - bounds: The lowest and highest amounts; nil for any from zero.
        ///   - allowsRange: Whether it may be a range.
        ///   - periods: The periods it may be per; empty for a price paid once.
        ///   - allowsNegotiable: Whether the owner may take offers below it.
        public init(
            isRequired: Bool = true,
            bounds: ClosedRange<Decimal>? = nil,
            allowsRange: Bool = false,
            periods: [Listing.Pricing.Period] = [],
            allowsNegotiable: Bool = true
        ) {
            self.isRequired = isRequired
            self.bounds = bounds
            self.allowsRange = allowsRange
            self.periods = periods
            self.allowsNegotiable = allowsNegotiable
        }
    }
}
