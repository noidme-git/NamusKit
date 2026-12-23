import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitPlaces

extension ListingQuery {
    /// Whether `listing` matches the query, once it's ``ListingQuery/normalized(locale:)`` with no locale: every word
    /// in its folded title and details, in the category or one under it in `tree`, and its attributes, price and
    /// place within the query's. The relays narrow a search by category and cells; this is the rest of it.
    func admits(_ listing: Listing, in tree: CategoryTree) -> Bool {
        let content = listing.content
        if !text.isEmpty {
            let folded = TextFolding.fold(content.title + "\n" + content.details, locale: nil)
            guard text.split(separator: " ").allSatisfy({ TextFolding.finds(String($0), in: folded) }) else {
                return false
            }
        }
        if let categoryID, !tree.isWithin(listing.categoryID, categoryID) {
            return false
        }
        guard constraints.allSatisfy({ $0.value.admits(content.attributes[$0.key]) }) else { return false }
        if let price {
            guard let amount = content.pricing?.amount, price.contains(amount) else { return false }
        }
        if case .around(let center, let radius) = area {
            guard let coordinate = content.locality?.coordinate, center.distance(to: coordinate) <= radius else {
                return false
            }
        }
        return true
    }
}

extension ListingQuery.Constraint {
    /// Whether a listing's value for the attribute meets the constraint; a missing value meets none.
    fileprivate func admits(_ value: AttributeValue?) -> Bool {
        switch (self, value) {
        case (.anyOf(let options), .choice(let chosen)?): !chosen.isDisjoint(with: options)
        case (.between(let bounds), .number(let number)?): bounds.contains(number)
        case (.between(let bounds), .money(let amount, _)?): bounds.contains(amount)
        case (.isOn, .flag(true)?): true
        default: false
        }
    }
}
