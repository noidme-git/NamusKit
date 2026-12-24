import Foundation

/// What a source knows of a person that bears on trusting them: when they were first seen, the marks issued about
/// them, how far they are from the person using the app, and how many contacts the two share.
///
/// Each of an app's sources knows some of these, such as its contacts the distance and shared contacts, and a server
/// the first-seen date and marks, and ``merging(_:)`` puts their answers together. A ``TrustPolicy`` weighs the result.
/// Pure value code: it doesn't log.
public struct TrustSignals: Sendable, Hashable {
    /// When the person was first seen, by whichever source saw them earliest; nil when no source knows.
    public var firstSeenDate: Date?
    /// The marks issued about the person, whoever issued them and whether or not they still hold: the policy picks
    /// those that count.
    public var marks: [VerificationMark]
    /// How many steps the person is from the one using the app: 0 for that person, 1 for one of their contacts or
    /// people they follow, 2 for one of those people's; nil when they're further or no source knows.
    public var distance: Int?
    /// How many contacts the person shares with the one using the app.
    public var sharedContacts: Int

    /// Creates the signals a source knows of a person, with nothing known by default.
    ///
    /// - Parameters:
    ///   - firstSeenDate: When the person was first seen, or nil when the source doesn't know.
    ///   - marks: The marks issued about the person.
    ///   - distance: How many steps the person is from the one using the app, or nil when further or unknown.
    ///   - sharedContacts: How many contacts the two share.
    public init(
        firstSeenDate: Date? = nil,
        marks: [VerificationMark] = [],
        distance: Int? = nil,
        sharedContacts: Int = 0
    ) {
        self.firstSeenDate = firstSeenDate
        self.marks = marks
        self.distance = distance
        self.sharedContacts = sharedContacts
    }

    /// These signals and `other`'s together, as two sources tell them of one person: the earlier first-seen date, the
    /// marks of both, each once and in the order they were told, the shorter distance and the larger count of shared
    /// contacts.
    ///
    /// Each source counts the contacts it sees, so the larger count stands rather than their sum, which would count
    /// a contact both see twice. What only one source knows stands as that source tells it.
    public func merging(_ other: TrustSignals) -> TrustSignals {
        var seen: Set<VerificationMark> = []
        return TrustSignals(
            firstSeenDate: Self.lesser(firstSeenDate, other.firstSeenDate),
            marks: (marks + other.marks).filter { seen.insert($0).inserted },
            distance: Self.lesser(distance, other.distance),
            sharedContacts: max(sharedContacts, other.sharedContacts)
        )
    }

    /// The lesser of two values either of which may be unknown: the known one when only one is.
    private static func lesser<Value: Comparable>(_ first: Value?, _ second: Value?) -> Value? {
        guard let first else { return second }
        guard let second else { return first }
        return min(first, second)
    }
}
