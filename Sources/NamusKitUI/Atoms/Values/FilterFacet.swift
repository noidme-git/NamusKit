import SwiftUI

/// One thing results can be narrowed by: a shopping filter ("Colour", "Price") or a partner preference ("Age",
/// "Height").
///
/// The app decides the facets, their options and their counts; the kit only shows them and keeps what the person
/// chose in a ``FilterSelection``. It does no searching, ranking or matching.
///
/// ```swift
/// FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
///     .init(id: "navy", title: Text("Navy"), count: 12),
///     .init(id: "olive", title: Text("Olive"), count: 0, isEnabled: false),
/// ], allowsMultiple: true))
/// FilterFacet(id: "price", title: Text("Price"), kind: .range(0...20_000, step: 500, format: .currency(code: "INR")))
/// FilterFacet(id: "height", title: Text("Height"), kind: .range(140...200, step: 1,
///     format: .length(.centimeters, usage: .personHeight)))
/// FilterFacet(id: "delivery", title: Text("Pay on delivery"), kind: .toggle)
/// ```
public struct FilterFacet: Sendable, Equatable, Identifiable {
    /// How a facet is chosen in.
    public enum Kind: Sendable, Equatable {
        /// A list of options: one of them, or any number where `allowsMultiple` is true.
        case options([Option], allowsMultiple: Bool)
        /// A span of numbers inside the bounds given, moved in steps of `step` from the lower bound (any amount when
        /// nil) and read as `format` says.
        ///
        /// The numbers are `Decimal`s, so a step of 0.1 or an amount of money stays exact: a chosen span is snapped
        /// onto the steps, and the app runs its query on the same numbers the person saw.
        case range(ClosedRange<Decimal>, step: Decimal? = nil, format: RangeFormat = .number)
        /// On or off, such as "Pay on delivery" or "Verified profiles only".
        case toggle
        /// A least rating, from 1 to `maximum`, such as "4 stars and up".
        case minimumRating(maximum: Int = 5)
    }

    /// One option of a facet, such as a colour or a brand.
    public struct Option: Sendable, Equatable, Identifiable {
        /// The option's identifier, unique in its facet. The kit's logs write it only redacted.
        public var id: String
        /// What the option is called.
        public var title: Text
        /// How many results it would show, when the app knows; nil to show no count.
        public var count: Int?
        /// Whether people can choose it now. A disabled option can still be cleared once chosen.
        public var isEnabled: Bool

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: The option's identifier, unique in its facet.
        ///   - title: What the option is called.
        ///   - count: How many results it would show; none by default.
        ///   - isEnabled: Whether people can choose it now; true by default.
        public init(id: String, title: Text, count: Int? = nil, isEnabled: Bool = true) {
            self.id = id
            self.title = title
            self.count = count
            self.isEnabled = isEnabled
        }
    }

    /// What the numbers of a range are, so the views read them in the person's locale.
    public enum RangeFormat: Sendable, Hashable {
        /// Plain numbers, such as ages: "18–30".
        case number
        /// Amounts of money in a currency, an ISO 4217 code: "₹500–₹2,000".
        ///
        /// The bounds, the step and the span chosen are in the currency's main unit: 500 is ₹500, 0.5 is 50 paise.
        /// Give a step of the currency's minor unit or a multiple of it; with no step, the app rounds a chosen span to
        /// the minor unit when it builds its query.
        case currency(code: String)
        /// Fractions shown as percentages: 0.1 reads "10%".
        case percent
        /// Lengths in `unit`, shown in the units the person's locale uses for `usage`: heights in centimetres or in
        /// feet and inches, distances in kilometres or miles.
        case length(UnitLength, usage: MeasurementFormatUnitUsage<UnitLength> = .general)
    }

    /// The facet's identifier, unique among the facets shown together. The kit's logs write it only redacted.
    public var id: String
    /// What the facet is called, such as "Colour".
    public var title: Text
    /// How it's chosen in.
    public var kind: Kind

    /// Creates a facet.
    ///
    /// - Parameters:
    ///   - id: The facet's identifier, unique among the facets shown together.
    ///   - title: What the facet is called.
    ///   - kind: How it's chosen in.
    public init(id: String, title: Text, kind: Kind) {
        self.id = id
        self.title = title
        self.kind = kind
    }
}
