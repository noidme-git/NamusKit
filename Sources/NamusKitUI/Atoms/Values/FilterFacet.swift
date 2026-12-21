import SwiftUI

/// One thing results can be narrowed by: a shopping filter ("Colour", "Price") or a partner preference ("Age",
/// "Height").
///
/// The app decides the facets, their options and their counts; the kit only shows them and keeps what the person
/// chose in a ``FilterSelection``. It doesn't search results, rank or match them: the one thing it finds is an option
/// in a long list a person searches, by the words the app gives it (``Option/searchTerms``).
///
/// ```swift
/// FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
///     .init(id: "navy", title: Text("Navy"), count: 12),
///     .init(id: "olive", title: Text("Olive"), count: 0, isEnabled: false),
/// ], allowsMultiple: true))
/// FilterFacet(id: "language", title: Text("Mother tongue"), kind: .options([
///     .init(id: "any", title: Text("Doesn't matter"), isExclusive: true),
///     .init(id: "hindi", title: Text("Hindi"), searchTerms: ["Hindi", "हिन्दी"]),
///     .init(id: "tamil", title: Text("Tamil"), searchTerms: ["Tamil", "தமிழ்"]),
/// ], allowsMultiple: true, isSearchable: true))
/// FilterFacet(id: "price", title: Text("Price"), kind: .range(0...20_000, step: 500, format: .currency(code: "INR")))
/// FilterFacet(id: "height", title: Text("Height"), kind: .range(140...200, step: 1,
///     format: .length(.centimeters, usage: .personHeight)))
/// FilterFacet(id: "delivery", title: Text("Pay on delivery"), kind: .toggle)
/// ```
public struct FilterFacet: Sendable, Equatable, Identifiable {
    /// How a facet is chosen in.
    public enum Kind: Sendable, Equatable {
        /// A list of options: one of them, or any number where `allowsMultiple` is true. Where `isSearchable` is
        /// true, the list is too long to show as chips, such as hundreds of communities or languages, and shows as a
        /// list the person can search instead, an ``OptionSearchList``, which finds each option by its
        /// ``Option/searchTerms``.
        case options([Option], allowsMultiple: Bool, isSearchable: Bool = false)
        /// A span of numbers inside the bounds given, moved in steps of `step` from the lower bound and read as
        /// `format` says. With no step, a person's span is kept to what its values show: money to its currency's
        /// minor units, and any other number to a hundredth of the range.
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
        /// Whether the option stands alone, such as "Any", "Doesn't matter" or "Open to all": in a facet that takes
        /// several options, choosing it clears the others, and choosing another clears it (see
        /// ``FilterSelection/toggleOption(_:in:)``). It's a choice like any other: it counts as one, and the app's
        /// query decides what it means.
        public var isExclusive: Bool
        /// The words a person may type to find the option in a list they search (``OptionSearchList``), such as its
        /// name, and its name in another script or spelling: "Tamil", "தமிழ்". They're matched whatever their case,
        /// accents or character widths, and never shown or written to a log. None, the default, where the option
        /// isn't searched for; one that stands alone shows whatever is searched. In a list a person searches, give
        /// every other option its words: no search finds one without, and the list writes a warning with how many.
        public var searchTerms: [String]
        /// The group the option shows in, under the group's heading, in a list a person searches
        /// (``OptionSearchList``), such as its first letter or its region; nil, the default, for none. The list
        /// starts a group wherever the group changes from one option to the next, so keep a group's options together.
        public var group: OptionGroup?
        /// What the app marks the option with, such as what reviewers felt about a topic, shown by a ``ChipGroup``'s
        /// chip before its title; nil, the default, for none. Other views of options show the title alone.
        public var mark: OptionMark?

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: The option's identifier, unique in its facet.
        ///   - title: What the option is called.
        ///   - count: How many results it would show; none by default.
        ///   - isEnabled: Whether people can choose it now; true by default.
        ///   - isExclusive: Whether it stands alone, clearing the others; false by default.
        ///   - searchTerms: The words a person may type to find it in a list they search; none by default.
        ///   - group: The group it shows in, under the group's heading, in a list a person searches; none by default.
        ///   - mark: What the app marks it with, shown by a chip group's chip; none by default.
        public init(
            id: String,
            title: Text,
            count: Int? = nil,
            isEnabled: Bool = true,
            isExclusive: Bool = false,
            searchTerms: [String] = [],
            group: OptionGroup? = nil,
            mark: OptionMark? = nil
        ) {
            self.id = id
            self.title = title
            self.count = count
            self.isEnabled = isEnabled
            self.isExclusive = isExclusive
            self.searchTerms = searchTerms
            self.group = group
            self.mark = mark
        }
    }

    /// What the numbers of a range are, so the views read them in the person's locale.
    public enum RangeFormat: Sendable, Hashable {
        /// Plain numbers, such as ages: "18–30".
        case number
        /// Amounts of money in a currency, an ISO 4217 code: "₹500–₹2,000".
        ///
        /// The bounds, the step and the span chosen are in the currency's main unit: 500 is ₹500, 0.5 is 50 paise.
        /// Give a step of the currency's minor unit or a multiple of it; with no step, a person's span is kept to the
        /// minor unit, ₹2,049.49.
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
