import NamusKitChatUI
import NamusKitContacts
import NamusKitCore
import NamusKitMessaging

extension ConversationRecord.ID {
    /// The record's identifier of a NamusKitMessaging conversation: its description, such as "direct:" and the
    /// person's fingerprint in hexadecimal, so every screen names one conversation the same way.
    ///
    /// ```swift
    /// inbox.model.selection = ConversationRecord.ID(chat.id)
    /// ```
    public init(_ id: Conversation.ID) {
        // A conversation's description is never empty, and a device identifier takes any other text.
        guard let record = ConversationRecord.ID(rawValue: id.description) else {
            preconditionFailure("A conversation's description makes a record's identifier")
        }
        self = record
    }
}

extension Conversation.ID {
    /// The NamusKitMessaging conversation a record's identifier names; nil for one ``ConversationRecord/ID/init(_:)``
    /// didn't make, such as an identifier of another backend's.
    ///
    /// ```swift
    /// if let selected = inbox.model.selection, let id = Conversation.ID(selected) {
    ///     try await messenger.acceptRequest(id)
    /// }
    /// ```
    public init?(_ id: ConversationRecord.ID) {
        self.init(id.rawValue)
    }
}

extension ConversationRecord.Subject {
    /// The record's subject for a NamusKitMessaging subject: the same identifier, under the same limits.
    init(_ subject: Conversation.Subject) {
        guard let record = ConversationRecord.Subject(rawValue: subject.rawValue) else {
            preconditionFailure("Both subjects take 1 to 128 bytes of UTF-8")
        }
        self = record
    }
}

extension Conversation.Subject {
    /// The NamusKitMessaging subject for a record's: the same identifier, under the same limits.
    init(_ subject: ConversationRecord.Subject) {
        guard let messaging = Conversation.Subject(rawValue: subject.rawValue) else {
            preconditionFailure("Both subjects take 1 to 128 bytes of UTF-8")
        }
        self = messaging
    }
}

extension ConversationRecord {
    /// A NamusKitMessaging conversation as the chat screens read it: one about a subject is a direct conversation with
    /// its person, and that subject.
    init(_ conversation: Conversation) {
        self.init(
            id: ID(conversation.id),
            kind: conversation.kind == .group ? .group : .direct,
            person: conversation.id.person.map(PersonID.init),
            subject: conversation.id.subject.map(Subject.init),
            title: conversation.title,
            isRequest: conversation.isRequest,
            isArchived: conversation.isArchived
        )
    }
}

extension ConversationRecord.Change {
    /// A change of one conversation's, as its screen follows it, from the store's change; nil for one that isn't
    /// about it. Everything removed, as by a data wipe, removes the conversation too.
    init?(_ change: MessageStore.Change, in id: Conversation.ID, offerKind: Message.Part.Kind) {
        switch change {
        case .conversationSaved(let conversation):
            guard conversation.id == id else { return nil }
            self = .conversationSaved(ConversationRecord(conversation))
        case .conversationRemoved(let removed):
            guard removed == id else { return nil }
            self = .conversationRemoved
        case .messagesSaved(let messages, let conversation):
            guard conversation == id else { return nil }
            self = .messagesSaved(messages.map { MessageRecord($0, offerKind: offerKind) })
        case .messagesRemoved(let keys, let conversation):
            guard conversation == id else { return nil }
            self = .messagesRemoved(keys.map(MessageRecord.Key.init))
        case .allRemoved:
            self = .conversationRemoved
        }
    }
}
