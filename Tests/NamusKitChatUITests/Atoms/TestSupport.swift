import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitMedia
import NamusKitUI

// Fixtures every level's tests share: people known by the app's own identifiers, their conversations, messages made
// in one line, and directories that name them.

/// The date tests start at: ManualClock's start, 1 January 2026, 00:00 UTC, a whole second.
let startDate = Date(timeIntervalSince1970: 1_767_225_600)

/// A date `seconds` after ``startDate``.
func at(_ seconds: TimeInterval) -> Date {
    startDate.addingTimeInterval(seconds)
}

/// A Gregorian calendar in UTC, so a day's start doesn't depend on the Mac's time zone.
let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// Someone in a test, whom the app knows by an identifier made from their name.
///
/// Every identifier the fixtures make holds "zebra", as every text the log tests write does, so a log that wrote one in
/// the clear shows.
struct TestPerson: Sendable {
    let name: String
    let id: PersonID

    init(_ name: String) {
        self.name = name
        id = PersonID(rawValue: "zebra-\(name)")!
    }

    /// How the test directory shows them.
    var author: AuthorSummary {
        AuthorSummary(id: id, name: name)
    }
}

/// The person viewing.
let you = TestPerson("you")
/// The person viewing's identifier, for directories, whose own `you` hides the person.
let yourID = you.id
/// Someone the person talks to.
let asha = TestPerson("asha")
/// A second person, in groups.
let ravi = TestPerson("ravi")

/// A conversation identifier a test writes out.
func conversationID(_ text: String) -> ConversationRecord.ID {
    ConversationRecord.ID(rawValue: text)!
}

/// The conversation with Asha.
let chat = ConversationRecord(id: conversationID("zebra-chat"), kind: .direct, person: asha.id)
/// A group with Asha and Ravi.
let team = ConversationRecord(id: conversationID("zebra-team"), kind: .group, title: "team")

/// A message identifier a test writes out.
func id(_ text: String) -> MessageRecord.ID {
    MessageRecord.ID(rawValue: text)!
}

/// The key of the message with identifier `text` that `person` wrote in `conversation`.
func key(
    _ text: String,
    from person: TestPerson = asha,
    in conversation: ConversationRecord.ID = chat.id
) -> MessageRecord.Key {
    MessageRecord.Key(conversationID: conversation, author: person.id, id: id(text))
}

/// A message from `person`, unread by default, in history when it was sent unless `inHistoryAt` says otherwise.
func incoming(
    _ text: String,
    id identifier: String = UUID().uuidString,
    from person: TestPerson = asha,
    in conversation: ConversationRecord.ID = chat.id,
    at seconds: TimeInterval = 0,
    inHistoryAt history: TimeInterval? = nil,
    attachments: [MessageRecord.Attachment] = [],
    inReplyTo: MessageRecord.ID? = nil,
    isRead: Bool = false,
    isDeleted: Bool = false,
    reactions: [MessageRecord.Reaction] = []
) -> MessageRecord {
    MessageRecord(
        key: key(identifier, from: person, in: conversation),
        direction: .incoming,
        sentDate: at(seconds),
        historyDate: history.map(at),
        body: MessageRecord.Body(text: text, attachments: attachments),
        inReplyTo: inReplyTo,
        isDeleted: isDeleted,
        reactions: reactions,
        isRead: isRead
    )
}

/// A message the person sent in `conversation`, as far as `status` says it got, in history when it was sent unless
/// `inHistoryAt` says otherwise.
func outgoing(
    _ text: String,
    id identifier: String = UUID().uuidString,
    in conversation: ConversationRecord = chat,
    at seconds: TimeInterval = 0,
    inHistoryAt history: TimeInterval? = nil,
    status: DeliveryStatus = .sent,
    attachments: [MessageRecord.Attachment] = [],
    inReplyTo: MessageRecord.ID? = nil,
    isEdited: Bool = false,
    isDeleted: Bool = false,
    reactions: [MessageRecord.Reaction] = []
) -> MessageRecord {
    MessageRecord(
        key: key(identifier, from: you, in: conversation.id),
        direction: .outgoing,
        sentDate: at(seconds),
        historyDate: history.map(at),
        body: MessageRecord.Body(text: text, attachments: attachments),
        inReplyTo: inReplyTo,
        isEdited: isEdited,
        isDeleted: isDeleted,
        reactions: reactions,
        status: status
    )
}

/// A part an app defines: a shared item, with its identifier as the payload.
let sharedItem = MessageRecord.Part(kind: "item", version: 1, payload: Data("5".utf8))

/// A reaction from `person`.
func reaction(_ emoji: String, by person: TestPerson, at seconds: TimeInterval = 0) -> MessageRecord.Reaction {
    MessageRecord.Reaction(author: person.id, emoji: emoji, date: at(seconds))
}

/// Names the test's people, and someone else as "Someone".
struct TestPeople: PeopleDirectory {
    var you = yourID
    var names: [PersonID: String] = [
        yourID: "you",
        asha.id: asha.name,
        ravi.id: ravi.name
    ]

    func author(_ person: PersonID) -> AuthorSummary {
        AuthorSummary(id: person, name: names[person] ?? "Someone")
    }
}

/// Holds the descriptions of some attachments' media, by reference.
struct TestMedia: MediaDirectory {
    var descriptors: [String: MediaDescriptor]

    func descriptor(for attachment: MessageRecord.Attachment) -> MediaDescriptor? {
        descriptors[attachment.reference]
    }
}

/// A description of media of `kind`, made for tests.
func descriptor(
    _ kind: MediaKind,
    byteCount: Int = 1_000,
    pixelSize: PixelSize? = nil,
    duration: Duration? = nil,
    levels: [Float]? = nil
) throws -> MediaDescriptor {
    try MediaDescriptor(
        kind: kind,
        byteCount: byteCount,
        contentHash: ContentHash(of: Data("media".utf8)),
        pixelSize: pixelSize,
        duration: duration,
        waveform: levels.map(Waveform.init(levels:))
    )
}

extension TimelineItem {
    /// The message item, or nil for a day or the unread line.
    var messageItem: MessageItem? {
        if case .message(let item) = self { return item }
        return nil
    }
}

extension Array where Element == TimelineItem {
    /// The message items, in order.
    var messageItems: [MessageItem] {
        compactMap(\.messageItem)
    }
}
