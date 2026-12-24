import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitUI

/// The people the tests talk about, by the identifiers an app would give them.
enum Cast {
    /// The person using the app.
    static let user = person("me")
    static let ana = person("ana")
    static let ben = person("ben")
    static let cleo = person("cleo")
    static let dev = person("dev")
    static let eve = person("eve")
    static let fay = person("fay")

    /// A person's ID from text the tests know is valid.
    static func person(_ text: String) -> PersonID {
        guard let id = PersonID(rawValue: text) else {
            preconditionFailure("A test's person ID isn't empty.")
        }
        return id
    }
}

/// The moment the tests start at: the manual clock's start, a whole second.
let testStart = Date(timeIntervalSince1970: 1_767_225_600)

extension ConversationRecord.ID {
    /// The conversation with `person`, as the tests' service names it.
    static func direct(_ person: PersonID) -> Self {
        Sample.conversationID("direct:\(person.rawValue)")
    }

    /// A group's conversation, as the tests' service names it.
    static func group(_ key: String) -> Self {
        Sample.conversationID("group:\(key)")
    }
}

/// Conversations and messages for the tests, sent `seconds` after ``testStart``.
enum Sample {
    /// A conversation's ID from text the tests know is valid.
    static func conversationID(_ text: String) -> ConversationRecord.ID {
        guard let id = ConversationRecord.ID(rawValue: text) else {
            preconditionFailure("A test's conversation ID isn't empty.")
        }
        return id
    }

    /// A message's ID from text the tests know is valid.
    static func messageID(_ text: String) -> MessageRecord.ID {
        guard let id = MessageRecord.ID(rawValue: text) else {
            preconditionFailure("A test's message ID isn't empty.")
        }
        return id
    }

    /// A subject from text the tests know is valid.
    static func subject(_ text: String) -> ConversationRecord.Subject {
        guard let subject = ConversationRecord.Subject(rawValue: text) else {
            preconditionFailure("A test's subject is 1 to 128 bytes.")
        }
        return subject
    }

    /// The conversation with `person`, about `subject` when one is given.
    static func direct(
        with person: PersonID,
        about subject: ConversationRecord.Subject? = nil,
        title: String? = nil,
        isArchived: Bool = false,
        isRequest: Bool = false
    ) -> ConversationRecord {
        let id = subject.map { conversationID("about:\(person.rawValue):\($0.rawValue)") } ?? .direct(person)
        return ConversationRecord(
            id: id,
            kind: .direct,
            person: person,
            subject: subject,
            title: title,
            isRequest: isRequest,
            isArchived: isArchived
        )
    }

    /// A group's conversation under `key`.
    static func group(_ key: String, title: String? = nil, isArchived: Bool = false) -> ConversationRecord {
        ConversationRecord(id: .group(key), kind: .group, title: title, isArchived: isArchived)
    }

    /// A message someone else wrote.
    static func incoming(
        _ text: String,
        in conversation: ConversationRecord.ID,
        from author: PersonID,
        at seconds: TimeInterval,
        id: String? = nil,
        isRead: Bool = false,
        replyingTo reply: MessageRecord.ID? = nil,
        attachments: [MessageRecord.Attachment] = [],
        isDeleted: Bool = false
    ) -> MessageRecord {
        MessageRecord(
            key: MessageRecord.Key(
                conversationID: conversation,
                author: author,
                id: id.map(messageID) ?? MessageRecord.ID()
            ),
            direction: .incoming,
            sentDate: testStart.addingTimeInterval(seconds),
            body: MessageRecord.Body(text: isDeleted ? "" : text, attachments: attachments),
            inReplyTo: reply,
            isDeleted: isDeleted,
            isRead: isRead
        )
    }

    /// A message the person wrote, as far as `status`.
    static func outgoing(
        _ text: String,
        in conversation: ConversationRecord.ID,
        status: DeliveryStatus = .sent,
        at seconds: TimeInterval,
        id: String? = nil,
        isDeleted: Bool = false
    ) -> MessageRecord {
        MessageRecord(
            key: MessageRecord.Key(
                conversationID: conversation,
                author: Cast.user,
                id: id.map(messageID) ?? MessageRecord.ID()
            ),
            direction: .outgoing,
            sentDate: testStart.addingTimeInterval(seconds),
            body: MessageRecord.Body(text: isDeleted ? "" : text),
            isDeleted: isDeleted,
            status: status
        )
    }

    /// A summary as a service lists it.
    static func summary(
        _ conversation: ConversationRecord,
        last: MessageRecord? = nil,
        unread: Int = 0,
        isMuted: Bool = false
    ) -> ConversationRecord.Summary {
        ConversationRecord.Summary(
            conversation: conversation,
            lastMessage: last,
            unreadCount: unread,
            muteEnd: isMuted ? .distantFuture : nil
        )
    }
}

/// A directory as an app keeps one: its contacts, the people it knows otherwise, its groups and its subjects. Anyone
/// else is named by ``strangerName(_:)``, as an app names someone it doesn't know by a short form of their key.
struct TestDirectory: InboxDirectory {
    var people: [PersonID: InboxPerson] = [:]
    var groups: [ConversationRecord.ID: InboxGroup] = [:]
    var subjects: [ConversationRecord.Subject: ThreadSummary.Subject] = [:]

    /// The name the tests' app gives someone it doesn't know.
    static func strangerName(_ person: PersonID) -> String {
        "#\(person.rawValue)"
    }

    func person(_ id: PersonID) -> InboxPerson {
        people[id] ?? InboxPerson(name: Self.strangerName(id))
    }

    func group(_ id: ConversationRecord.ID) -> InboxGroup? {
        groups[id]
    }

    func subject(_ subject: ConversationRecord.Subject, in id: ConversationRecord.ID) -> ThreadSummary.Subject? {
        subjects[subject]
    }

    /// Adds `person` to the contacts as `name`.
    mutating func addContact(_ person: PersonID, named name: String) {
        people[person] = InboxPerson(name: name, isContact: true)
    }

    /// Blocks `person`, or unblocks them.
    mutating func setBlocked(_ isBlocked: Bool, _ person: PersonID) {
        var shown = self.person(person)
        shown.isBlocked = isBlocked
        people[person] = shown
    }
}
