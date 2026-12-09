/// Something the person asked of a conversation that didn't happen, for the screen to tell them: a message that
/// couldn't be sent, an edit that couldn't be saved, history that couldn't be read.
///
/// A ``ConversationModel`` keeps its latest failure in ``ConversationModel/failure`` until the screen dismisses it.
/// The error says why: a ``ConversationError`` when the model turned the action down itself, as for an edit whose
/// window closed while the person typed; otherwise what the service threw, such as NamusKitMessaging's
/// `MessagingError` for a message too large to send. Its description may hold details that aren't for the person to
/// read; word the message from the operation and the error's case.
public struct ConversationFailure: Sendable, Identifiable, Equatable {
    /// What didn't happen.
    public enum Operation: Sendable, Hashable, CaseIterable {
        /// Opening the conversation: its latest messages couldn't be read.
        case load
        /// Reading older messages.
        case loadOlderMessages
        /// Sending a message.
        case send
        /// Saving new words for a message.
        case edit
        /// Reacting to a message, or taking a reaction back.
        case react
        /// Sending a message again.
        case retry
        /// Deleting a message for everyone.
        case delete
        /// Removing a message from this device.
        case removeMessage
    }

    /// The failure's identifier, new for each failure, so the same failure twice shows twice.
    public let id: Int
    /// What didn't happen.
    public let operation: Operation
    /// Why.
    public let error: any Error

    /// Whether two values are the same failure.
    public static func == (lhs: ConversationFailure, rhs: ConversationFailure) -> Bool {
        lhs.id == rhs.id && lhs.operation == rhs.operation
    }
}
