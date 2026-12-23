import NamusKitCore

/// What went wrong in this kit: a request that can't be carried out, data from someone else that can't be used, or a
/// history store that failed.
///
/// Errors opening sealed data are NamusKitIdentity's own `IdentityError`, and a device that's locked or full reports
/// NamusKitCore's `CoreError`.
public enum MessagingError: Error, Equatable, Sendable {
    /// The store holds no conversation with that ID, or, for a group's, the messenger's ``GroupMembership`` holds no
    /// such group.
    case conversationNotFound
    /// The store holds no message with that ID.
    case messageNotFound
    /// The conversation isn't well formed: a group's needs an identifier of 1 to 128 bytes and can't be a request. Or
    /// it's a group's, and the ``Messenger`` was made without a ``GroupMembership``, so takes part in no group. Or
    /// it's about a subject, and the ``Messenger`` files per person (``ConversationFiling/perPerson``).
    case invalidConversation
    /// The message has nothing to send: no text beyond white space and no attachment, or a part without text to stand
    /// for it.
    case emptyMessage
    /// A reaction is empty, or longer than 64 bytes of UTF-8.
    case invalidReaction
    /// The message is too large to send: more than 1 MiB once encoded.
    case tooLarge
    /// Only a message's author can change or delete it for everyone, and only while it isn't deleted; and no edit
    /// changes a step of an offer, or makes a message one, as a step is answered or withdrawn instead.
    case notEditable
    /// This device's identity isn't among the group's members: it left the group, or was taken out of it.
    case notAMember
    /// Received data was written in a format version this kit doesn't read, most likely by a newer version.
    case unsupportedVersion
    /// Received data doesn't parse, or breaks a limit, such as an identifier that's too long.
    case malformedPayload
    /// The history store failed, with SQLite's result code.
    case storageFailed(code: Int32)
}

extension MessagingError: LoggableError {
    /// The case, and SQLite's result code for ``storageFailed(code:)``.
    public var logDescription: String {
        switch self {
        case .storageFailed(let code): "MessagingError.storageFailed \(code)"
        default: "MessagingError.\(self)"
        }
    }
}

extension MessagingError {
    /// The level a log writes `error` at: a warning for a request or received data this kit turned down, and an
    /// error for anything else, such as a history store that failed.
    static func logLevel(of error: any Error) -> LogLevel {
        guard let error = error as? MessagingError else { return .error }
        switch error {
        case .conversationNotFound, .messageNotFound, .invalidConversation, .emptyMessage, .invalidReaction, .tooLarge,
             .notEditable, .notAMember, .unsupportedVersion, .malformedPayload:
            return .warning
        case .storageFailed:
            return .error
        }
    }
}
