import SwiftUI

/// An offer on a purchase, such as a bank card discount, a coupon or cashback, in the app's words.
///
/// The kit works out no discounts and checks no codes: it shows what the app passes in, lets people copy the code,
/// and shows the terms on request. Whether an offer applies to the order is the app's to say, with its own numbers.
///
/// ```swift
/// Promotion(
///     id: "bank-10",
///     title: Text("10% off with select bank cards"),
///     detail: Text("Up to ₹1,500 on orders over ₹5,000"),
///     terms: Text(termsMarkdown)
/// )
/// Promotion(
///     id: "save-200",
///     title: Text("₹200 off orders over ₹999"),
///     code: "SAVE200",
///     status: .ineligible(reason: Text("Add ₹200 more to use this coupon"), progress: 0.8)
/// )
/// ```
public struct Promotion: Sendable, Equatable, Identifiable {
    /// Whether an offer applies to the order now, as the app worked it out.
    public enum Status: Sendable, Equatable {
        /// It can be used on the order.
        case applicable
        /// It's in use on the order.
        case applied
        /// It can't be used yet, with the app's reason, and how far the order is towards it from 0 to 1 when the app
        /// measures that, such as the basket's total against the least the offer needs.
        case ineligible(reason: Text, progress: Double? = nil)

        /// The status the views show: an ineligible offer's progress kept inside 0 to 1, and none for a progress that
        /// isn't a number; the status itself otherwise.
        var resolved: Status {
            guard case .ineligible(let reason, let progress?) = self else { return self }
            return .ineligible(reason: reason, progress: progress.shownFraction)
        }
    }

    /// The offer's identifier. The kit's logs write it only redacted.
    public var id: String
    /// What the offer gives.
    public var title: Text
    /// More about it, such as a limit or who it's for; nil for none.
    public var detail: Text?
    /// The code to enter at checkout, exactly as typed. A `String`, not a `Text`, since people copy it. Nil when the
    /// offer needs no code.
    public var code: String?
    /// The offer's terms and conditions, shown on request; nil for none.
    public var terms: Text?
    /// Whether it applies to the order now.
    public var status: Status

    /// Creates an offer.
    ///
    /// - Parameters:
    ///   - id: The offer's identifier.
    ///   - title: What the offer gives.
    ///   - detail: More about it; none by default.
    ///   - code: The code to enter at checkout; none by default.
    ///   - terms: The terms and conditions; none by default.
    ///   - status: Whether it applies to the order now; applicable by default.
    public init(
        id: String,
        title: Text,
        detail: Text? = nil,
        code: String? = nil,
        terms: Text? = nil,
        status: Status = .applicable
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.code = code
        self.terms = terms
        self.status = status
    }
}
