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
/// A kind is identified by ``id``: the kit's own kinds by fixed identifiers, the app's by the identifier it gives.
/// Two kinds are equal when their identifiers are, so a custom kind's title or symbol can change without it becoming
/// another kind.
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

    /// Whether two kinds have the same identifier.
    public static func == (lhs: VerificationKind, rhs: VerificationKind) -> Bool {
        lhs.id == rhs.id
    }

    /// Hashes the identifier, as equality compares it.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
