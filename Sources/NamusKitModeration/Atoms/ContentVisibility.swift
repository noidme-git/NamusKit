/// Whether to show a subject: as it is, behind a warning, or not at all, and why, as ``VisibilityPolicy`` decides.
///
/// Pure value code: it doesn't log.
public enum ContentVisibility: Sendable, Hashable {
    /// Show it as it is.
    case show
    /// Show it once the person asks to see it, past this warning.
    case warn(ContentWarning)
    /// Don't show it, for this reason.
    case hide(HideReason)
}

extension ContentVisibility {
    /// Why a subject isn't shown.
    public enum HideReason: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person blocked who made it, the subject itself, or where it sits.
        case blocked
        /// The operator's deny list denies it.
        case denied
        /// The operator labelled it with one of the policy's hiding labels, such as removed or held.
        case labelled
        /// The operator shows only what it approved, and hasn't approved it.
        case awaitingApproval
        /// Its text holds a word or topic the person blocked.
        case blockedWord
    }
}
