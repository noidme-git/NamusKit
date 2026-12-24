import Foundation

/// Where a request between the person using the app and someone else stands, from the person's side: a request to
/// connect, to be introduced, to see photos or details, or any other the app makes.
///
/// The app decides what a request is and how it moves on; the kit shows where it stands, in its own words, and offers
/// the ``RequestAction``s that apply to it. A request the person withdrew, or one the app lets them send again, is
/// ``notSent`` once more.
///
/// ```swift
/// let status: RequestStatus = switch request?.state {
/// case nil: .notSent
/// case .pending: request?.isFromMe == true ? .sent : .received
/// case .accepted: .accepted
/// case .declined: .declined
/// case .expired: .expired
/// }
/// ```
public enum RequestStatus: Sendable, Hashable, CaseIterable {
    /// No request yet: the person may send one.
    case notSent
    /// The person sent one, which waits for an answer.
    case sent
    /// The person received one, which waits for their answer.
    case received
    /// Accepted, by whichever of the two received it.
    case accepted
    /// Declined, by whichever of the two received it.
    case declined
    /// It ran out before anyone answered.
    case expired

    /// What the request's place says where it shows in words: "Request sent", "Accepted", "Declined" or "Expired";
    /// nil while there's none, or while it waits for the person's answer, which its buttons ask for.
    ///
    /// "Accepted", "Declined" and "Expired" are keyed: adjectives about the request, which other languages may make
    /// agree with it, where an offer's in a conversation agree with the offer.
    var words: LocalizedStringResource? {
        switch self {
        case .notSent, .received:
            nil
        case .sent:
            LocalizedStringResource(
                "Request sent",
                bundle: #bundle,
                comment: """
                    Where a request the person sent stands, such as a request to connect: it waits for the other \
                    person's answer.
                    """
            )
        case .accepted:
            LocalizedStringResource(
                "request-status.accepted",
                defaultValue: "Accepted",
                bundle: #bundle,
                comment: """
                    Where a request between two people stands, such as a request to connect: it was accepted. An \
                    adjective about the request.
                    """
            )
        case .declined:
            LocalizedStringResource(
                "request-status.declined",
                defaultValue: "Declined",
                bundle: #bundle,
                comment: """
                    Where a request between two people stands, such as a request to connect: it was declined. An \
                    adjective about the request.
                    """
            )
        case .expired:
            Self.expiredWords
        }
    }

    /// "Expired": what a request that ran out says, and what its time left turns to as it runs out. Keyed: an
    /// adjective about the request, which other languages may make agree with it, where a profile tile's "Expired" is
    /// about the profile.
    static var expiredWords: LocalizedStringResource {
        LocalizedStringResource(
            "request-status.expired",
            defaultValue: "Expired",
            bundle: #bundle,
            comment: """
                Where a request between two people stands, such as a request to connect: it ran out before anyone \
                answered it. Also what its time left turns to as it runs out. An adjective about the request.
                """
        )
    }
}
