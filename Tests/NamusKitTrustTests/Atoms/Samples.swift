import Foundation
import NamusKitCore
import NamusKitTrust

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}

/// Invented, neutral sample data: a person using the app, an operator who runs the service, an issuer, the person's
/// contacts and strangers, on dates around one fixed moment.
enum Samples {
    /// The person using the app.
    static let myself = PersonID.sample("person-me")
    /// One of the service's operators.
    static let support = PersonID.sample("operator-1")
    /// An issuer the app trusts, other than the operators.
    static let issuer = PersonID.sample("issuer-1")
    /// An issuer the app doesn't trust.
    static let otherIssuer = PersonID.sample("issuer-2")
    /// One of the person's contacts.
    static let friend = PersonID.sample("friend-1")
    /// One of the friend's contacts, whom the person doesn't know.
    static let friendOfFriend = PersonID.sample("friend-of-friend-1")
    /// Someone with no link to the person.
    static let stranger = PersonID.sample("stranger-1")

    /// The moment the samples are set around: 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The moment `days` days after ``now``, or before it for a negative count.
    static func day(_ days: Double) -> Date {
        now.addingTimeInterval(days * 86_400)
    }

    /// A mark that `issuer` issued about `subject` a month before ``now``, checking a phone number, which expires at
    /// `expirationDate`.
    static func phoneMark(
        _ id: String = "mark-1",
        about subject: PersonID = stranger,
        by issuer: PersonID = issuer,
        expirationDate: Date? = nil
    ) -> VerificationMark {
        VerificationMark(
            id: .sample(id),
            kind: .phone,
            checked: "Phone number checked",
            subject: subject,
            issuer: issuer,
            issuedDate: day(-30),
            expirationDate: expirationDate
        )
    }
}
