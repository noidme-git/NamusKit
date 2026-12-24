import NamusKitTrust

extension TrustAssessment {
    /// The status the person's name shows: ``TrustHighlight/official`` for one of the app's operators, whatever their
    /// account's age; ``TrustHighlight/newAccount`` for a new account of anyone else but the person using the app; and
    /// nil for everyone else.
    ///
    /// ```swift
    /// let shown = assessment.highlight.map { Highlight($0, official: official, newAccount: newAccount) }
    /// ```
    public var highlight: TrustHighlight? {
        switch standing {
        case .operator:
            .official
        case .me:
            nil
        case .known, .checked, .unknown:
            isNewAccount ? .newAccount : nil
        }
    }
}
