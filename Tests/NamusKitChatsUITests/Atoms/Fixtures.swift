import Foundation
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting

/// The people the tests talk about. Their keys come from fixed seeds, so they're the same on every run. Names of
/// people, groups and folders, and words of messages, hold "zebra", so the log tests can check none reaches a log.
enum Cast {
    /// The person using the app.
    static let me = Identity(testSeed: "me")
    static let ana = Identity(testSeed: "ana").publicIdentity
    static let ben = Identity(testSeed: "ben").publicIdentity
    static let cleo = Identity(testSeed: "cleo").publicIdentity
    static let dev = Identity(testSeed: "dev").publicIdentity
    static let eve = Identity(testSeed: "eve").publicIdentity
}

/// The moment the tests start at: the manual clock's start, a whole second.
let testStart = Date(timeIntervalSince1970: 1_767_225_600)

/// Messages for the tests, sent `seconds` after ``testStart``.
enum Sample {
    /// A message someone else wrote.
    static func incoming(
        _ text: String,
        in conversation: Conversation.ID,
        from author: PublicIdentity,
        at seconds: TimeInterval,
        id: String? = nil,
        isRead: Bool = false,
        replyingTo reply: Message.ID? = nil,
        attachments: [Attachment] = [],
        isDeleted: Bool = false
    ) -> Message {
        Message(
            id: id.flatMap(Message.ID.init(rawValue:)) ?? Message.ID(),
            conversationID: conversation,
            author: author.fingerprint,
            direction: .incoming,
            sentDate: testStart.addingTimeInterval(seconds),
            body: Message.Body(text: isDeleted ? "" : text, attachments: attachments),
            inReplyTo: reply,
            isDeleted: isDeleted,
            isRead: isRead
        )
    }

    /// A message the person wrote, at `state` with each of `recipients`.
    static func outgoing(
        _ text: String,
        in conversation: Conversation.ID,
        to recipients: [PublicIdentity],
        state: DeliveryState = .accepted,
        at seconds: TimeInterval,
        id: String? = nil,
        isDeleted: Bool = false
    ) -> Message {
        Message(
            id: id.flatMap(Message.ID.init(rawValue:)) ?? Message.ID(),
            conversationID: conversation,
            author: Cast.me.publicIdentity.fingerprint,
            direction: .outgoing,
            sentDate: testStart.addingTimeInterval(seconds),
            body: Message.Body(text: isDeleted ? "" : text),
            isDeleted: isDeleted,
            deliveryStates: Dictionary(uniqueKeysWithValues: recipients.map { ($0.fingerprint, state) })
        )
    }

    /// A summary as a message store lists it.
    static func summary(
        _ conversation: Conversation,
        last: Message? = nil,
        unread: Int = 0
    ) -> ConversationSummary {
        ConversationSummary(conversation: conversation, lastMessage: last, unreadCount: unread)
    }

    /// A message ID from text the tests know is valid.
    static func messageID(_ text: String) -> Message.ID {
        guard let id = Message.ID(rawValue: text) else {
            preconditionFailure("A test's message ID is 1 to 128 bytes.")
        }
        return id
    }
}
