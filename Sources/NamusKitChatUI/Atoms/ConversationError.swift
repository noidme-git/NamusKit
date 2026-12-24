import NamusKitUI

/// Why a ``ConversationModel`` turned down something the person asked before it reached the
/// ``ConversationService``.
///
/// What the app's service throws, such as its own error for a message too large to send, reaches
/// ``ConversationFailure`` as it is; these are the model's own reasons.
public enum ConversationError: Error, Sendable, Hashable {
    /// The message doesn't allow the action now, by the model's ``MessageActionPolicy``: a message that didn't fail
    /// can't be sent again, a failed one can't be reacted to, someone else's can't be deleted for everyone, and an
    /// edit or deletion window may have closed while the menu was open.
    case notAllowed(MessageAction)
    /// The message isn't among those the timeline shows: it was removed, or its page hasn't been read.
    case messageNotShown
    /// The conversation isn't open, so nothing was sent: it's still opening, or it couldn't be read, was closed or
    /// was removed.
    case notOpen
    /// The conversation is a request the person hasn't accepted, which the policy doesn't let them answer.
    case requestNotAccepted
    /// The offer doesn't allow the step now: it isn't the person's turn, the offer has ended or lapsed, or the app's
    /// offer policy hides the step, as a marketplace's rules may hide a counter past its last round.
    case offerNotAllowed(OfferSummary.Step)
    /// The step breaks a rule of offer steps, so it can't be sent: a make or a counter that names no amount above
    /// zero, a currency that isn't three capital letters, or an expiry on a step that ends the offer.
    case invalidOffer
}
