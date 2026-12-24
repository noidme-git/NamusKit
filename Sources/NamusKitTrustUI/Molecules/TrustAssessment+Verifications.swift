import NamusKitTrust
import NamusKitUI

extension TrustAssessment {
    /// What was checked about the person, as the badges after their name show it, such as an inbox person's or a
    /// provider card's verifications: each kind of the assessment's marks once, as
    /// `VerificationKind.init(_:systemImage:)` shows it.
    ///
    /// The kinds come in one order, whatever order the marks come in: a phone number, an email address, an identity,
    /// a business, a photo and a purchase, as NamusKitTrust lists its kinds, then the kinds issuers name themselves,
    /// by name. Of two marks of one kind, such as two issuers' checks of one phone number, the first in ``marks``
    /// shows. The marks are those that counted when the person was assessed, so a mark that had expired by then shows
    /// nothing.
    ///
    /// ```swift
    /// InboxPerson(name: name, verifications: assessment.verificationKinds(systemImage: "checkmark.seal"))
    /// ```
    ///
    /// - Parameter systemImage: The SF Symbol of a mark the kit has no kind of its own for: a business's, or a kind
    ///   its issuer names itself.
    public func verificationKinds(systemImage: String) -> [VerificationKind] {
        var seen: Set<String> = []
        let shown = marks.compactMap { mark -> (place: Int, kind: VerificationKind)? in
            let kind = VerificationKind(mark, systemImage: systemImage)
            guard seen.insert(kind.id).inserted else { return nil }
            return (mark.kind.place, kind)
        }
        return shown.sorted { ($0.place, $0.kind.id) < ($1.place, $1.kind.id) }.map(\.kind)
    }
}

extension VerificationMark.Kind {
    /// The kind's place among the badges, as NamusKitTrust lists its kinds; the kinds issuers name themselves last.
    fileprivate var place: Int {
        switch self {
        case .phone: 0
        case .email: 1
        case .identity: 2
        case .business: 3
        case .photo: 4
        case .purchase: 5
        case .custom: 6
        }
    }
}
