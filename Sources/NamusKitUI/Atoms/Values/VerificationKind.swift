import SwiftUI

/// What was checked about a person, a seller or a review: the mark a verification badge shows.
///
/// The app decides what is verified and how; the kit only shows the mark, in its own words for the kinds it knows
/// ("Photo verified") and in the app's words for its own.
///
/// ```swift
/// let verifications: [VerificationKind] = [
///     .photo,
///     .phone,
///     .custom(id: "background", title: Text("Background checked"), systemImage: "shield")
/// ]
/// ```
///
/// A kind is identified by ``id``: the kit's own kinds by fixed identifiers, the app's by the identifier it gives, so a
/// row of badges keeps each badge when the app changes its words. Two kinds are equal when they're the same kind with
/// the same identifier, words and symbol, so a custom kind whose words or symbol change counts as a change, and a
/// custom kind is never equal to one of the kit's own. A kind hashes by its identifier alone, since `Text` can't be
/// hashed.
public enum VerificationKind: Sendable, Hashable, Identifiable {
    /// The person's identity, against an official document.
    case identity
    /// The person's photos, against the person.
    case photo
    /// The person's phone number.
    case phone
    /// The person's email address.
    case email
    /// The reviewer bought what they reviewed.
    case purchase
    /// The seller, by the marketplace.
    case seller
    /// Something else the app checks: its identifier, its words and an SF Symbol to show it.
    ///
    /// The identifier must differ from the kit's own kinds' (see ``id``); the kit's logs write it only redacted.
    case custom(id: String, title: Text, systemImage: String)

    /// The kind's identifier: "identity", "photo", "phone", "email", "purchase" or "seller" for the kit's own kinds,
    /// and the app's identifier for a custom kind.
    public var id: String {
        switch self {
        case .identity: "identity"
        case .photo: "photo"
        case .phone: "phone"
        case .email: "email"
        case .purchase: "purchase"
        case .seller: "seller"
        case .custom(let id, _, _): id
        }
    }

    /// Hashes the identifier alone: equal kinds have equal identifiers, so they hash alike.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
