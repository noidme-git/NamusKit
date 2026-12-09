import SwiftUI

/// What was checked about a person, a seller or a review: the mark a verification badge shows.
///
/// The app decides what is verified and how; the kit only shows the mark, in its own words for the kinds it knows
/// ("Photo verified") and in the app's words for its own.
///
/// ```swift
/// let verifications: [VerificationKind] = [.photo, .phone, .custom(Text("Background checked"), systemImage: "shield")]
/// ```
public enum VerificationKind: Sendable, Equatable {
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
    /// Something else the app checks, in its own words, with an SF Symbol to show it.
    case custom(Text, systemImage: String)
}
