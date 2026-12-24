extension ConversationRecord {
    /// A change to one conversation, as its service's stream of changes reports it.
    ///
    /// A ``ConversationService`` reports a conversation's changes in the order they happened, so a screen that shows
    /// each one as it comes matches what the service holds.
    public enum Change: Sendable, Hashable {
        /// The conversation was saved: something about it changed, as when the person accepts a request.
        case conversationSaved(ConversationRecord)
        /// The conversation was removed from this device, with its messages.
        case conversationRemoved
        /// Messages were saved: new ones, and changes to those there, such as an edit, a reaction or a receipt.
        case messagesSaved([MessageRecord])
        /// Messages were removed from this device.
        case messagesRemoved([MessageRecord.Key])
    }
}
