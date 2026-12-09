/// Why a ``ConversationModel`` turned down something the person asked before it reached the
/// ``ConversationService``.
///
/// What the service throws, such as NamusKitMessaging's `MessagingError` for a message too large to send, reaches
/// ``ConversationFailure`` as it is; these are the model's own reasons.
public enum ConversationError: Error, Sendable, Hashable {
    /// The message doesn't allow the action now, by the model's ``MessageActionPolicy``: a message that didn't fail
    /// can't be sent again, a failed one can't be reacted to, someone else's can't be deleted for everyone, and an
    /// edit or deletion window may have closed while the menu was open.
    case notAllowed(MessageAction)
    /// The message isn't among those the timeline shows: it was removed, or its page hasn't been read.
    case messageNotShown
    /// The conversation is a request the person hasn't accepted, which the policy doesn't let them answer.
    case requestNotAccepted
}
