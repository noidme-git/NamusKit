import SwiftUI

/// The answer to "can it be delivered here, and when?", as the app worked it out for a postal code.
///
/// The kit does no geocoding and knows no delivery areas: the app checks the code and passes back this estimate, and
/// the views show it. The arrival, cut-off, fee and payment on delivery describe a deliverable order; the notes say
/// more either way, such as why it can't be delivered. The title is the app's own lead words for its promise, since
/// what it promises and what it calls it are the app's to say. ``DeliveryCheck`` shows the arrival, the fee, payment
/// on delivery and the notes, deliverable or not, and leaves out the title and the cut-off. ``DeliveryPromiseLine``
/// shows the title, the arrival, the fee and the cut-off of an order it can deliver, and the title and the notes of
/// one it can't: a deliverable order's notes aren't part of its promise, so the line leaves them out.
///
/// The kit shows the dates as the app gives them, and never moves a cut-off or makes one up; its logs never write
/// either date.
///
/// ```swift
/// DeliveryEstimate(
///     isDeliverable: true,
///     title: Text("Free delivery"),
///     arrival: tomorrow...dayAfter,
///     cutoff: today5PM,
///     fee: Price(amount: 0, currencyCode: "INR"),
///     acceptsPaymentOnDelivery: true
/// )
/// ```
public struct DeliveryEstimate: Sendable, Equatable {
    /// Whether it can be delivered to the code checked.
    public var isDeliverable: Bool
    /// The app's lead words for its promise, such as what kind of delivery it is; nil for none.
    public var title: Text?
    /// When it would arrive, from the earliest to the latest day; nil when the app has no date. A single day is a
    /// range from that day to itself.
    public var arrival: ClosedRange<Date>?
    /// The moment an order has to be placed by to arrive as ``arrival`` says; nil for none.
    public var cutoff: Date?
    /// What delivery costs; zero for free delivery, and nil when the app has no fee to show.
    public var fee: Price?
    /// Whether the person can pay when it's delivered.
    public var acceptsPaymentOnDelivery: Bool
    /// More the app wants to say, in its own words, such as why it can't be delivered.
    public var notes: [Text]

    /// Creates an estimate.
    ///
    /// - Parameters:
    ///   - isDeliverable: Whether it can be delivered to the code checked.
    ///   - title: The app's lead words for its promise; none by default.
    ///   - arrival: When it would arrive; none by default.
    ///   - cutoff: When an order has to be placed by to arrive then; none by default.
    ///   - fee: What delivery costs; none by default.
    ///   - acceptsPaymentOnDelivery: Whether the person can pay on delivery; false by default.
    ///   - notes: More the app wants to say; none by default.
    public init(
        isDeliverable: Bool,
        title: Text? = nil,
        arrival: ClosedRange<Date>? = nil,
        cutoff: Date? = nil,
        fee: Price? = nil,
        acceptsPaymentOnDelivery: Bool = false,
        notes: [Text] = []
    ) {
        self.isDeliverable = isDeliverable
        self.title = title
        self.arrival = arrival
        self.cutoff = cutoff
        self.fee = fee
        self.acceptsPaymentOnDelivery = acceptsPaymentOnDelivery
        self.notes = notes
    }
}
