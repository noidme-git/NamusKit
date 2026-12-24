import NamusKitUI

extension Highlight {
    /// The highlight a name shows for a status from trust, as the app shows each: its own words, symbol and tone.
    ///
    /// ```swift
    /// let official = Highlight(Text("Official"), systemImage: "checkmark.shield.fill")
    /// let newAccount = Highlight(Text("New account"), tone: .warning)
    ///
    /// InboxPerson(
    ///     name: name,
    ///     highlight: assessment.highlight.map { Highlight($0, official: official, newAccount: newAccount) }
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - highlight: The status, such as `TrustAssessment.highlight`.
    ///   - official: How the app shows one of its operators.
    ///   - newAccount: How the app shows a new account.
    public init(_ highlight: TrustHighlight, official: Highlight, newAccount: Highlight) {
        self = switch highlight {
        case .official: official
        case .newAccount: newAccount
        }
    }
}
