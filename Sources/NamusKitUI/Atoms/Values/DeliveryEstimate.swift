import SwiftUI

/// The answer to "can it be delivered here, and when?", as the app worked it out for a postal code.
///
/// The kit does no geocoding and knows no delivery areas: the app checks the code and passes back this estimate, and
/// the views show it. The arrival, fee and payment on delivery describe a deliverable order; the notes are shown
/// either way, such as why it can't be delivered.
///
/// ```swift
/// DeliveryEstimate(
///     isDeliverable: true,
///     arrival: tomorrow...dayAfter,
///     fee: Price(amount: 0, currencyCode: "INR"),
///     acceptsPaymentOnDelivery: true
/// )
/// ```
public struct DeliveryEstimate: Sendable, Equatable {
    /// Whether it can be delivered to the code checked.
    public var isDeliverable: Bool
    /// When it would arrive, from the earliest to the latest day; nil when the app has no date. A single day is a
    /// range from that day to itself.
    public var arrival: ClosedRange<Date>?
    /// What delivery costs; zero for free delivery, and nil when the app has no fee to show.
    public var fee: Price?
    /// Whether the person can pay when it's delivered.
    public var acceptsPaymentOnDelivery: Bool
    /// More the app wants to say, in its own words, such as a cut-off time or why it can't be delivered.
    public var notes: [Text]

    /// Creates an estimate.
    ///
    /// - Parameters:
    ///   - isDeliverable: Whether it can be delivered to the code checked.
    ///   - arrival: When it would arrive; none by default.
    ///   - fee: What delivery costs; none by default.
    ///   - acceptsPaymentOnDelivery: Whether the person can pay on delivery; false by default.
    ///   - notes: More the app wants to say; none by default.
    public init(
        isDeliverable: Bool,
        arrival: ClosedRange<Date>? = nil,
        fee: Price? = nil,
        acceptsPaymentOnDelivery: Bool = false,
        notes: [Text] = []
    ) {
        self.isDeliverable = isDeliverable
        self.arrival = arrival
        self.fee = fee
        self.acceptsPaymentOnDelivery = acceptsPaymentOnDelivery
        self.notes = notes
    }
}
