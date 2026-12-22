import Foundation
import NamusKitChatUI
import NamusKitIdentity
import NamusKitMedia
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting
import NamusKitUI

// Fixtures every level's tests share: people with fixed keys, their conversations, messages made in one line, and
// directories that name them.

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

/// Someone in a test, with keys worked out from their name.
struct TestPerson: Sendable {
    let name: String
    let identity: Identity

    init(_ name: String) {
        self.name = name
        identity = Identity(testSeed: name)
    }

    var fingerprint: Fingerprint {
        identity.fingerprint
    }

    var publicIdentity: PublicIdentity {
        identity.publicIdentity
    }

    /// How the test directory shows them.
    var author: AuthorSummary {
        AuthorSummary(id: fingerprint, name: name)
    }
}

/// The person viewing.
let you = TestPerson("you")
/// The person viewing's fingerprint, for directories, whose own `you` hides the person.
let yourFingerprint = you.fingerprint
/// Someone the person talks to.
let asha = TestPerson("asha")
/// A second person, in groups.
let ravi = TestPerson("ravi")

/// The conversation with Asha.
let chat = Conversation(with: asha.publicIdentity)
/// A group with Asha and Ravi.
let team = Conversation(group: "team", participants: [asha.publicIdentity, ravi.publicIdentity])

/// A message identifier a test writes out.
func id(_ text: String) -> Message.ID {
    Message.ID(rawValue: text)!
}

/// A message from `person`, unread by default.
func incoming(
    _ text: String,
    id identifier: String = UUID().uuidString,
    from person: TestPerson = asha,
    in conversation: Conversation.ID = chat.id,
    at seconds: TimeInterval = 0,
    attachments: [Message.Attachment] = [],
    inReplyTo: Message.ID? = nil,
    isRead: Bool = false,
    isDeleted: Bool = false,
    reactions: [Reaction] = []
) -> Message {
    Message(
        id: id(identifier),
        conversationID: conversation,
        author: person.fingerprint,
        direction: .incoming,
        sentDate: at(seconds),
        body: Message.Body(text: text, attachments: attachments),
        inReplyTo: inReplyTo,
        isDeleted: isDeleted,
        reactions: reactions,
        isRead: isRead
    )
}

/// A message the person sent, in `state` for every participant of `conversation`.
func outgoing(
    _ text: String,
    id identifier: String = UUID().uuidString,
    in conversation: Conversation = chat,
    at seconds: TimeInterval = 0,
    state: DeliveryState = .accepted,
    attachments: [Message.Attachment] = [],
    inReplyTo: Message.ID? = nil,
    editedAt edit: TimeInterval? = nil,
    isDeleted: Bool = false,
    reactions: [Reaction] = []
) -> Message {
    Message(
        id: id(identifier),
        conversationID: conversation.id,
        author: you.fingerprint,
        direction: .outgoing,
        sentDate: at(seconds),
        body: Message.Body(text: text, attachments: attachments),
        inReplyTo: inReplyTo,
        editDate: edit.map(at),
        isDeleted: isDeleted,
        reactions: reactions,
        deliveryStates: Dictionary(uniqueKeysWithValues: conversation.participants.map { ($0.fingerprint, state) })
    )
}

/// A reaction from `person`.
func reaction(_ emoji: String, by person: TestPerson, at seconds: TimeInterval = 0) -> Reaction {
    Reaction(author: person.fingerprint, emoji: emoji, date: at(seconds))
}

/// Names the test's people, and someone else as "Someone".
struct TestPeople: PeopleDirectory {
    var you = yourFingerprint
    var names: [Fingerprint: String] = [
        yourFingerprint: "you",
        asha.fingerprint: asha.name,
        ravi.fingerprint: ravi.name
    ]

    func author(_ person: Fingerprint) -> AuthorSummary {
        AuthorSummary(id: person, name: names[person] ?? "Someone")
    }
}

/// Holds the descriptions of some attachments' media, by reference.
struct TestMedia: MediaDirectory {
    var descriptors: [String: MediaDescriptor]

    func descriptor(for attachment: Message.Attachment) -> MediaDescriptor? {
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
