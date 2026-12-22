import Foundation
import NamusKitIdentity
import NamusKitSync
import NamusKitWire

/// What one device sends another about a conversation: a message, a change to one, or receipts.
///
/// It travels sealed to its recipient with NamusKitIdentity, with the associated data `messaging-event-v1`, so its
/// sender is proven by the sealing, not written in it, and an event never opens as another kind of sealed data, nor
/// another kind as an event. Its bytes are a NamusKitWire envelope, version 1, whose payload is TLV records with LEB128
/// tags and lengths:
///
/// | Tag | Field | Value |
/// |---|---|---|
/// | 1 | kind | varint: 1 message, 2 edit, 3 deletion, 4 reaction, 5 receipt |
/// | 2 | id | UTF-8: the event's ID, which for a message is the message's ID |
/// | 3 | group | UTF-8: the group's ID; absent in a conversation with one person |
/// | 4 | date | varint: milliseconds since 1970, by the sender's clock |
/// | 5 | text | UTF-8: a message's or an edit's text |
/// | 6 | attachment | records, repeated: reference (1), content type (2), byte count (3), name (4) |
/// | 7 | target | UTF-8: the message a message replies to, or an edit, deletion or reaction changes |
/// | 8 | emoji | UTF-8: a reaction; absent when a reaction is taken back |
/// | 9 | receipt | varint: 1 delivered, 2 read |
/// | 10 | acknowledged | UTF-8, repeated: the IDs of the events a receipt is for |
/// | 11 | subject | UTF-8: what a conversation with one person is about; absent otherwise, and unread beside a group |
/// | 12 | part | records: kind (1), version (2), payload (3); a message's or an edit's part, the text its fallback |
///
/// Readers skip tags they don't know, and report a kind they don't know as ``Content/unknown``, so later versions
/// can add both. A reader that skips a part reads the text alone, which is why a part needs text that isn't blank.
struct Event: Sendable, Equatable {
    /// What the event says.
    enum Content: Sendable, Equatable {
        /// A new message.
        case message(Message.Body, inReplyTo: Message.ID?)
        /// New text and part for a message the sender wrote; a nil part removes the one it had.
        case edit(Message.ID, text: String, part: Message.Part? = nil)
        /// The sender deleted a message they wrote, for everyone.
        case deletion(Message.ID)
        /// The sender reacted to a message, or took their reaction back (nil).
        case reaction(Message.ID, emoji: String?)
        /// The sender received, or read, the events with these IDs.
        case receipt(Outbox.Receipt, ids: [String])
        /// A kind this version doesn't know, from a newer sender.
        case unknown(kind: UInt64)
    }

    /// The event's ID: a message's own ID, or a fresh one for anything else. The recipient acknowledges it.
    var id: String
    /// The group's ID, or nil in a conversation with one person.
    var group: String?
    /// What its conversation with one person is about, or nil: for one about nothing in particular, a group's, and
    /// receipts, which count wherever their messages are.
    var subject: Conversation.Subject?
    /// When the sender sent it, by their clock.
    var date: Date
    /// What it says.
    var content: Content

    /// The message an edit, a deletion or a reaction changes; nil for other events.
    var target: Message.ID? {
        switch content {
        case .edit(let id, _, _), .deletion(let id), .reaction(let id, _): id
        case .message, .receipt, .unknown: nil
        }
    }

    /// Whether only the author of the message it changes sends it: an edit or a deletion, which they make after the
    /// message, by the same clock, so its date is no earlier than the message's.
    var isAuthorsChange: Bool {
        switch content {
        case .edit, .deletion: true
        case .message, .reaction, .receipt, .unknown: false
        }
    }

    /// Whether the recipient sends a delivery receipt for it: for everything but receipts.
    var isAcknowledged: Bool {
        if case .receipt = content { return false }
        return true
    }
}

// MARK: Sealing

extension Event {
    /// The associated data every event is sealed with: this kind of sealed data's own label.
    static let associatedData = Data("messaging-event-v1".utf8)

    /// The event sealed from `sender` to `recipient`, as a transport carries it.
    ///
    /// - Throws: ``MessagingError/tooLarge`` when its bytes would be more than a reader takes, and NamusKitIdentity's
    ///   `IdentityError` if CryptoKit can't sign or seal, which isn't expected.
    func sealed(from sender: Identity, to recipient: PublicIdentity) throws -> Data {
        try sender.seal(encoded(), to: recipient, authenticating: Self.associatedData)
    }

    /// An event opened from the data sealed to a device.
    struct Opened {
        /// The event.
        let event: Event
        /// The identity that sealed it.
        let sender: PublicIdentity
        /// The size of the event's bytes.
        let byteCount: Int
    }

    /// Opens data sealed to `identity` and reads the event in it.
    ///
    /// - Throws: NamusKitIdentity's `IdentityError` when the data doesn't open, as when it was sealed to someone else
    ///   or isn't an event; ``MessagingError/unsupportedVersion`` or ``MessagingError/malformedPayload`` when what it
    ///   holds can't be read.
    static func open(_ sealedData: Data, by identity: Identity) throws -> Opened {
        let (bytes, sender) = try identity.open(sealedData, authenticating: associatedData)
        return Opened(event: try Event(decoding: bytes), sender: sender, byteCount: bytes.count)
    }
}

// MARK: Encoding

extension Event {
    /// The versions of the format.
    enum Version: UInt8 {
        case first = 1
    }

    private enum Tag {
        static let kind: UInt64 = 1
        static let id: UInt64 = 2
        static let group: UInt64 = 3
        static let date: UInt64 = 4
        static let text: UInt64 = 5
        static let attachment: UInt64 = 6
        static let target: UInt64 = 7
        static let emoji: UInt64 = 8
        static let receipt: UInt64 = 9
        static let acknowledged: UInt64 = 10
        static let subject: UInt64 = 11
        static let part: UInt64 = 12
    }

    private enum Kind {
        static let message: UInt64 = 1
        static let edit: UInt64 = 2
        static let deletion: UInt64 = 3
        static let reaction: UInt64 = 4
        static let receipt: UInt64 = 5
    }

    /// The largest event a reader takes, in bytes: far more than any message needs, so nothing huge is parsed.
    static let maximumByteCount = 1 << 20
    /// The most attachments a message carries.
    static let maximumAttachmentCount = 100
    /// The most events one receipt acknowledges.
    static let maximumAcknowledgedCount = 1_000
    /// The longest reaction, in UTF-8 bytes.
    static let maximumEmojiByteCount = 64

    private static let envelope = EnvelopeFormat<Version>()

    /// The event's bytes.
    ///
    /// - Throws: ``MessagingError/tooLarge`` when they'd be more than a reader takes.
    func encoded() throws(MessagingError) -> Data {
        var writer = RecordWriter()
        writer.append(Tag.id, id)
        if let group {
            writer.append(Tag.group, group)
        }
        if let subject {
            writer.append(Tag.subject, subject.rawValue)
        }
        writer.append(Tag.date, date)
        Self.write(content, to: &writer)
        let bytes: Data
        do {
            bytes = try Self.envelope.encode(writer.encoded(), version: .first)
        } catch {
            throw .malformedPayload
        }
        guard bytes.count <= Self.maximumByteCount else { throw .tooLarge }
        return bytes
    }

    /// Writes what `content` says.
    private static func write(_ content: Content, to writer: inout RecordWriter) {
        switch content {
        case .message(let body, let inReplyTo):
            writer.append(Tag.kind, Kind.message)
            writer.append(Tag.text, body.text)
            for attachment in body.attachments {
                writer.append(Tag.attachment, attachment.encoded)
            }
            if let inReplyTo {
                writer.append(Tag.target, inReplyTo.rawValue)
            }
            write(body.part, to: &writer)
        case .edit(let target, let text, let part):
            writer.append(Tag.kind, Kind.edit)
            writer.append(Tag.target, target.rawValue)
            writer.append(Tag.text, text)
            write(part, to: &writer)
        case .deletion(let target):
            writer.append(Tag.kind, Kind.deletion)
            writer.append(Tag.target, target.rawValue)
        case .reaction(let target, let emoji):
            writer.append(Tag.kind, Kind.reaction)
            writer.append(Tag.target, target.rawValue)
            if let emoji {
                writer.append(Tag.emoji, emoji)
            }
        case .receipt(let receipt, let ids):
            writer.append(Tag.kind, Kind.receipt)
            writer.append(Tag.receipt, receipt == .read ? 2 : 1)
            for id in ids {
                writer.append(Tag.acknowledged, id)
            }
        case .unknown(let kind):
            writer.append(Tag.kind, kind)
        }
    }

    /// Writes a message's or an edit's part, if it has one: nothing for none, as before parts.
    private static func write(_ part: Message.Part?, to writer: inout RecordWriter) {
        if let part {
            writer.append(Tag.part, part.encoded)
        }
    }

    /// Reads an event.
    ///
    /// - Throws: ``MessagingError/unsupportedVersion`` for a format version this kit doesn't read, and
    ///   ``MessagingError/malformedPayload`` for bytes that don't parse, miss a field the kind needs, or break a limit.
    init(decoding bytes: Data) throws(MessagingError) {
        guard bytes.count <= Self.maximumByteCount else { throw .malformedPayload }
        let envelope: VersionedEnvelope<Version>
        do {
            envelope = try Self.envelope.decode(bytes)
        } catch {
            throw .malformedPayload
        }
        let payload: Data
        switch envelope {
        case .known(.first, let known): payload = known
        case .unknown: throw .unsupportedVersion
        }
        let reader = try RecordReader(payload)
        guard let kind = try reader.number(Tag.kind),
              let id = try reader.string(Tag.id), Message.ID(rawValue: id) != nil,
              let date = try reader.date(Tag.date)
        else { throw .malformedPayload }
        let group = try reader.string(Tag.group)
        if let group, !Conversation.ID.isValidGroupID(group) { throw .malformedPayload }
        // Not even read beside a group, so a later version can give groups subjects of their own.
        let subject = try group == nil ? Self.subject(in: reader) : nil

        self.init(
            id: id, group: group, subject: subject, date: date, content: try Self.content(of: kind, in: reader)
        )
    }

    /// What an event of `kind` says, read from its records.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when a field the kind needs is missing or breaks a limit.
    private static func content(of kind: UInt64, in reader: RecordReader) throws(MessagingError) -> Content {
        switch kind {
        case Kind.message:
            return try message(in: reader)
        case Kind.edit:
            guard let text = try reader.string(Tag.text), !text.allSatisfy(\.isWhitespace) else {
                throw .malformedPayload
            }
            return .edit(try target(in: reader), text: text, part: try part(in: reader))
        case Kind.deletion:
            return .deletion(try target(in: reader))
        case Kind.reaction:
            let emoji = try reader.string(Tag.emoji)
            if let emoji, emoji.isEmpty || emoji.utf8.count > maximumEmojiByteCount { throw .malformedPayload }
            return .reaction(try target(in: reader), emoji: emoji)
        case Kind.receipt:
            return try receipt(in: reader)
        default:
            return .unknown(kind: kind)
        }
    }

    /// A message's content.
    private static func message(in reader: RecordReader) throws(MessagingError) -> Content {
        let encodedAttachments = reader.all(Tag.attachment)
        guard encodedAttachments.count <= maximumAttachmentCount else { throw .malformedPayload }
        var attachments: [Message.Attachment] = []
        for encoded in encodedAttachments {
            attachments.append(try Message.Attachment(encoded: encoded))
        }
        let body = Message.Body(
            text: try reader.string(Tag.text) ?? "", attachments: attachments, part: try part(in: reader)
        )
        guard !body.isEmpty else { throw .malformedPayload }
        let inReplyTo = try reader.string(Tag.target).map { text throws(MessagingError) in
            guard let id = Message.ID(rawValue: text) else { throw .malformedPayload }
            return id
        }
        return .message(body, inReplyTo: inReplyTo)
    }

    /// A receipt's content.
    private static func receipt(in reader: RecordReader) throws(MessagingError) -> Content {
        let receipt: Outbox.Receipt
        switch try reader.number(Tag.receipt) {
        case 1: receipt = .delivered
        case 2: receipt = .read
        default: throw .malformedPayload
        }
        let encodedIDs = reader.all(Tag.acknowledged)
        guard !encodedIDs.isEmpty, encodedIDs.count <= maximumAcknowledgedCount else { throw .malformedPayload }
        var ids: [String] = []
        for encoded in encodedIDs {
            let acknowledged = try RecordReader.string(encoded)
            guard Message.ID(rawValue: acknowledged) != nil else { throw .malformedPayload }
            ids.append(acknowledged)
        }
        return .receipt(receipt, ids: ids)
    }

    /// What an event's conversation with one person is about, or nil when it names nothing.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't a subject's 1 to 128 bytes of UTF-8.
    private static func subject(in reader: RecordReader) throws(MessagingError) -> Conversation.Subject? {
        try reader.string(Tag.subject).map { text throws(MessagingError) in
            guard let subject = Conversation.Subject(rawValue: text) else { throw .malformedPayload }
            return subject
        }
    }

    /// The part a message or an edit carries, or nil when it carries none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it doesn't read as a part, or breaks a part's limits.
    private static func part(in reader: RecordReader) throws(MessagingError) -> Message.Part? {
        try reader.data(Tag.part).map { bytes throws(MessagingError) in try Message.Part(encoded: bytes) }
    }

    /// The message an edit, deletion or reaction changes.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it's missing or isn't a valid ID.
    private static func target(in reader: RecordReader) throws(MessagingError) -> Message.ID {
        guard let text = try reader.string(Tag.target), let id = Message.ID(rawValue: text) else {
            throw .malformedPayload
        }
        return id
    }
}

extension Event.Content {
    /// The kind of content, without what it holds, for logs.
    var logName: String {
        switch self {
        case .message: "message"
        case .edit: "edit"
        case .deletion: "deletion"
        case .reaction: "reaction"
        case .receipt: "receipt"
        case .unknown: "unknown"
        }
    }
}
