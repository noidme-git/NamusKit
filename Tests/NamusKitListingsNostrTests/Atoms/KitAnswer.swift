import Foundation
import NamusKitListings

/// What came of a listing's change, as the relay vectors write it: the state the listing is in once the app's relay
/// has it, or the kit's error, by its case's name, with the fields and codes of an invalid listing's problems and the
/// wait, in whole seconds, of a rate limit.
struct KitAnswer: Encodable, Sendable, Equatable {
    var state: String?
    var error: String?
    var fields: [String]?
    var codes: [String]?
    var retryAfter: Int64?

    /// The answer to a change that gave `listing`.
    init(_ listing: Listing) {
        state = listing.state.rawValue
    }

    /// The answer to a change that threw `error`.
    init(_ error: ListingsError) {
        switch error {
        case .invalid(let problems):
            self.error = "invalid"
            fields = problems.map { Self.name(of: $0.field) }
            codes = problems.map { Self.code(of: $0.kind) }
        case .rateLimited(let retryAfter):
            self.error = "rateLimited"
            self.retryAfter = retryAfter?.components.seconds
        default:
            self.error = String(error.logDescription.dropFirst("ListingsError.".count))
        }
    }

    /// The answer to a change, whichever way it went.
    init(_ result: Result<Listing, ListingsError>) {
        switch result {
        case .success(let listing): self.init(listing)
        case .failure(let error): self.init(error)
        }
    }

    /// A field's name, as `AreaListingService` names a listing's fields; an attribute's with its key.
    private static func name(of field: ListingField) -> String {
        switch field {
        case .category: "category"
        case .title: "title"
        case .details: "details"
        case .price: "price"
        case .photos: "photos"
        case .locality: "locality"
        case .attribute(let key): "attribute:\(key.rawValue)"
        }
    }

    /// A problem's code: a backend's own, or the kit's case's name.
    private static func code(of kind: ListingProblem.Kind) -> String {
        switch kind {
        case .rejected(let code, _): code
        default: String(describing: kind).prefix { $0 != "(" }.description
        }
    }
}
