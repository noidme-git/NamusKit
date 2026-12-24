/// How far a person can be trusted, as a ``TrustPolicy`` weighs what the app's sources know of them: their standing,
/// the marks that count, and whether their account is new.
///
/// A screen shows it with the app's own words and marks: the kit adds none. Pure value code: it doesn't log.
public struct TrustAssessment: Sendable, Hashable {
    /// Where a person stands with the one using the app, from the closest to the least known.
    public enum Standing: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person using the app.
        case me
        /// One of the app's operators, by one of the operators' own keys: the people who run the service.
        case `operator`
        /// Someone the person using the app knows, through their contacts, within the policy's distance.
        case known
        /// Someone the person doesn't know, with at least one mark that counts.
        case checked
        /// Someone the person doesn't know, with no mark that counts.
        case unknown
    }

    /// Where the person stands.
    public var standing: Standing
    /// The person's marks that count: about them, from issuers the policy trusts, and valid when assessed, each
    /// issuer's mark once. A mark's identifier is unique only among its issuer's marks, so two issuers' marks may share
    /// one: a list tells the marks apart by issuer and identifier together.
    public var marks: [VerificationMark]
    /// Whether the person's account is new: first seen within the policy's age for a new account, or never seen by
    /// any source. It's told whatever the standing, so a screen decides whether to show it for the person using the
    /// app or an operator.
    public var isNewAccount: Bool

    /// Creates an assessment, as a policy makes one, or for a preview.
    ///
    /// - Parameters:
    ///   - standing: Where the person stands.
    ///   - marks: The person's marks that count.
    ///   - isNewAccount: Whether the person's account is new.
    public init(standing: Standing, marks: [VerificationMark] = [], isNewAccount: Bool = false) {
        self.standing = standing
        self.marks = marks
        self.isNewAccount = isNewAccount
    }
}
