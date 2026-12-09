import SwiftUI

/// An offer on a purchase, such as a bank card discount, a coupon or cashback, in the app's words.
///
/// The kit works out no discounts and checks no codes: it shows what the app passes in, lets people copy the code,
/// and shows the terms on request.
///
/// ```swift
/// Promotion(
///     id: "bank-10",
///     title: Text("10% off with select bank cards"),
///     detail: Text("Up to ₹1,500 on orders over ₹5,000"),
///     terms: Text(termsMarkdown)
/// )
/// ```
public struct Promotion: Sendable, Equatable, Identifiable {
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

    /// Creates an offer.
    ///
    /// - Parameters:
    ///   - id: The offer's identifier.
    ///   - title: What the offer gives.
    ///   - detail: More about it; none by default.
    ///   - code: The code to enter at checkout; none by default.
    ///   - terms: The terms and conditions; none by default.
    public init(id: String, title: Text, detail: Text? = nil, code: String? = nil, terms: Text? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.code = code
        self.terms = terms
    }
}
