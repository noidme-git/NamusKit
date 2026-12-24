import Foundation
import NamusKitCore

/// How an app weighs what its sources know of a person: who runs the service, whose marks count, how long an account
/// stays new, and how far through contacts a person is still known.
///
/// It decides in this order, the first that holds:
///
/// 1. the person using the app stands as ``TrustAssessment/Standing/me``;
/// 2. one of the operators' own keys stands as ``TrustAssessment/Standing/operator``, and nothing else does: no mark,
///    whoever issued it, makes an operator, so a stranger can't pose as the service's own support;
/// 3. someone within ``knownDistance`` stands as ``TrustAssessment/Standing/known``;
/// 4. someone with at least one mark that counts stands as ``TrustAssessment/Standing/checked``;
/// 5. anyone else stands as ``TrustAssessment/Standing/unknown``.
///
/// A mark counts when it's about the person, from one of ``trustedIssuers`` and valid at the moment assessed, and each
/// issuer's mark counts once: of two copies with one issuer and identifier, such as a renewed copy beside the old one,
/// the copy that holds longest counts, one with no expiration date before any with one. An account is new when no
/// source has seen it, or when it was first seen less than ``newAccountAge`` before. Pure value code: it doesn't log.
public struct TrustPolicy: Sendable, Hashable {
    /// The operators' own keys: the people who run the service, such as its support.
    public var operators: Set<PersonID>
    /// Whose marks count, or none for the operators': marks from anyone else are ignored.
    public var trustedIssuers: Set<PersonID>
    /// How long after it was first seen an account stays new.
    public var newAccountAge: Duration
    /// The most steps through contacts at which a person is known: 1 for the contacts of the person using the app,
    /// 2 for theirs too.
    public var knownDistance: Int

    /// Creates a policy for a service run by `operators`.
    ///
    /// - Parameters:
    ///   - operators: The operators' own keys.
    ///   - trustedIssuers: Whose marks count; when empty, the operators'.
    ///   - newAccountAge: How long an account stays new: 14 days by default.
    ///   - knownDistance: The most steps through contacts at which a person is known: 2 by default, for the contacts
    ///     of the person using the app and theirs.
    public init(
        operators: Set<PersonID>,
        trustedIssuers: Set<PersonID> = [],
        newAccountAge: Duration = .seconds(14 * 86_400),
        knownDistance: Int = 2
    ) {
        self.operators = operators
        self.trustedIssuers = trustedIssuers
        self.newAccountAge = newAccountAge
        self.knownDistance = knownDistance
    }

    /// Weighs what the app's sources know of `person`, for `me`, the person using the app, at `date`.
    ///
    /// - Parameters:
    ///   - person: The person to weigh.
    ///   - me: The person using the app.
    ///   - signals: What the app's sources know of `person`, merged.
    ///   - date: The moment to weigh them at, which marks must be valid at.
    /// - Returns: Where the person stands, the marks that count, each issuer's mark once in the place the signals
    ///   first hold it, and whether their account is new.
    public func assess(_ person: PersonID, me: PersonID, signals: TrustSignals, at date: Date) -> TrustAssessment {
        let issuers = trustedIssuers.isEmpty ? operators : trustedIssuers
        let marks = Self.longestHeld(signals.marks.filter { mark in
            mark.subject == person && issuers.contains(mark.issuer) && mark.isValid(at: date)
        })
        let standing: TrustAssessment.Standing =
            if person == me {
                .me
            } else if operators.contains(person) {
                .operator
            } else if let distance = signals.distance, distance <= knownDistance {
                .known
            } else if marks.isEmpty == false {
                .checked
            } else {
                .unknown
            }
        let isNewAccount = signals.firstSeenDate.map { date.timeIntervalSince($0) < newAccountAge.timeInterval } ?? true
        return TrustAssessment(standing: standing, marks: marks, isNewAccount: isNewAccount)
    }

    /// `marks` with each issuer's mark once, in the place of its first copy: the copy that holds longest, one with no
    /// expiration date before any with one, and the first of those that hold as long.
    ///
    /// A mark's identifier is unique only among its issuer's marks, so a mark is its issuer and identifier together.
    private static func longestHeld(_ marks: [VerificationMark]) -> [VerificationMark] {
        var places: [MarkKey: Int] = [:]
        var held: [VerificationMark] = []
        for mark in marks {
            let key = MarkKey(issuer: mark.issuer, id: mark.id)
            guard let place = places[key] else {
                places[key] = held.count
                held.append(mark)
                continue
            }
            if holdsLonger(mark, than: held[place]) {
                held[place] = mark
            }
        }
        return held
    }

    /// Whether `mark` holds longer than `other`: with no expiration date against one, or with a later one.
    private static func holdsLonger(_ mark: VerificationMark, than other: VerificationMark) -> Bool {
        switch (mark.expirationDate, other.expirationDate) {
        case (nil, .some): true
        case let (.some(date), .some(otherDate)): date > otherDate
        default: false
        }
    }

    /// One issuer's mark, whichever copy: its issuer and its identifier.
    private struct MarkKey: Hashable {
        let issuer: PersonID
        let id: VerificationMark.ID
    }
}
