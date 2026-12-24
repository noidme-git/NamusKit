import Foundation
import NamusKitCore
import NamusKitPlaces

extension ListingQuery {
    /// Whether `listing` meets every part of the query: its words, its category, its constraints, its price and its
    /// area. It's the kit's one matcher: a backend that searches on the device, or checks on the device what a
    /// coarser search found, decides with it, so every search finds the same listings for the same query.
    ///
    /// - **Words:** each word of the query, folded as ``normalized(locale:)`` folds it, starts a word of the
    ///   listing's title or details, folded the same way: "bike" finds "e-bike", but "cycle" doesn't find "bicycle".
    ///   A word typed part-way up to a Devanagari nasal finds the word it starts, as "हिन्" finds "हिन्दी".
    /// - **Category:** the listing is in the query's category, or in one under it in `categories`.
    /// - **Constraints:** each attribute's value is one of the options asked for, a number or an amount within the
    ///   span, or a flag that's on. A listing with no value for an attribute meets no constraint on it, and a
    ///   constraint that holds every listing, as ``normalized(locale:)`` drops, holds this one.
    /// - **Price:** the listing's price is in `currencyCode`, and the price, or some part of its range, is within the
    ///   query's span.
    /// - **Area:** the listing is in the region, or within the radius of the point, plus `areaTolerance`. A listing
    ///   with no place, or none of the kind the area asks for, isn't in it.
    ///
    /// It doesn't look at the listing's state: whether a listing is live is the caller's to decide. It's pure value
    /// code, so it doesn't log.
    ///
    /// ```swift
    /// let found = listings.filter { query.matches($0, in: tree, currencyCode: "EUR", locale: nil) }
    /// ```
    ///
    /// - Parameters:
    ///   - listing: The listing.
    ///   - categories: The marketplace's catalogue, for the categories under the query's; nil when there's none, so
    ///     only listings in the query's category itself match it.
    ///   - currencyCode: The marketplace's currency, as an ISO 4217 code such as "EUR". A price or an amount in
    ///     another currency can't be compared with the query's, so it doesn't match.
    ///   - locale: The language the words are folded in, for case; nil for none, as a backend that must match the
    ///     same way for everyone does.
    ///   - areaTolerance: How far beyond a radius a listing may be, for a backend that keeps places only roughly;
    ///     none by default.
    /// - Returns: Whether the listing meets the query.
    public func matches(
        _ listing: Listing,
        in categories: CategoryTree?,
        currencyCode: String,
        locale: Locale?,
        areaTolerance: Distance = .zero
    ) -> Bool {
        let query = normalized(locale: locale)
        let content = listing.content
        guard query.wordsMatch(content, locale: locale), query.categoryHolds(listing, in: categories) else {
            return false
        }
        guard query.constraints.allSatisfy({ key, constraint in
            constraint.admits(content.attributes[key], currencyCode: currencyCode)
        }) else {
            return false
        }
        if let price = query.price, !price.holds(content.pricing, currencyCode: currencyCode) {
            return false
        }
        if let area = query.area, !area.holds(content.locality, tolerance: areaTolerance) {
            return false
        }
        return true
    }

    // MARK: Parts

    /// Whether every word of the normalized query starts a word of `content`'s folded title or details.
    private func wordsMatch(_ content: ListingContent, locale: Locale?) -> Bool {
        guard !text.isEmpty else { return true }
        let folded = Array(TextFolding.fold(content.title + "\n" + content.details, locale: locale).unicodeScalars)
        return text.split(separator: " ").allSatisfy { word in Self.startsAWord(String(word), in: folded) }
    }

    /// Whether the listing is in the query's category or, by `categories`, in one under it.
    private func categoryHolds(_ listing: Listing, in categories: CategoryTree?) -> Bool {
        guard let categoryID else { return true }
        return listing.categoryID == categoryID || categories?.isWithin(listing.categoryID, categoryID) == true
    }

    /// Whether a folded word starts a word of folded text: it's found at the text's start, or after a character
    /// that's no part of a word, such as a space, a hyphen or a stop. A word that ends in a Devanagari nasal, as one
    /// typed part-way does, is also looked for with the nasal written as an anusvara, as the fold writes it.
    private static func startsAWord(_ word: String, in text: [Unicode.Scalar]) -> Bool {
        let forms = [word] + [TextFolding.anusvaraForm(ofPrefix: word)].compactMap { $0 }
        var isAtStartOfWord = true
        for index in text.indices {
            if isAtStartOfWord, forms.contains(where: { text[index...].starts(with: $0.unicodeScalars) }) {
                return true
            }
            isAtStartOfWord = !isPartOfWord(text[index])
        }
        return false
    }

    /// Whether a character code is part of a word: a letter, a mark written with one, or a digit.
    private static func isPartOfWord(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark:
            return true
        default:
            return properties.isAlphabetic || properties.numericType != nil
        }
    }
}

extension ListingQuery.Constraint {
    /// Whether a listing's value for the attribute meets the constraint: a missing value meets none, and an amount
    /// meets a span only in `currencyCode`.
    fileprivate func admits(_ value: AttributeValue?, currencyCode: String) -> Bool {
        switch (self, value) {
        case (.anyOf(let options), .choice(let chosen)?): !chosen.isDisjoint(with: options)
        case (.between(let bounds), .number(let number)?): bounds.contains(number)
        case (.between(let bounds), .money(let amount, let code)?): code == currencyCode && bounds.contains(amount)
        case (.isOn, .flag(true)?): true
        default: false
        }
    }
}

extension ListingQuery.Bounds {
    /// Whether a price in `currencyCode`, or some part of its range, is within the span; no price, or one in another
    /// currency, isn't.
    fileprivate func holds(_ pricing: Listing.Pricing?, currencyCode: String) -> Bool {
        guard let pricing, pricing.currencyCode == currencyCode else { return false }
        let ends = [pricing.amount, pricing.upperAmount ?? pricing.amount]
        guard let lowest = ends.min(), let highest = ends.max() else { return false }
        if let lower, highest < lower { return false }
        if let upper, upper < lowest { return false }
        return true
    }
}

extension ListingQuery.Area {
    /// Whether a listing at `locality` is in the area: in its region, or within its radius plus `tolerance`.
    fileprivate func holds(_ locality: Listing.Locality?, tolerance: Distance) -> Bool {
        switch self {
        case .region(let code):
            locality?.regionCode == code
        case .around(let centre, let radius):
            locality?.coordinate.map { centre.distance(to: $0) <= radius + tolerance } ?? false
        }
    }
}
