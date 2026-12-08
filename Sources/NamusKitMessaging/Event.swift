import Foundation
import NamusKitSync
import NamusKitWire

/// What one device sends another about a conversation: a message, a change to one, or receipts.
///
/// It travels sealed to its recipient with NamusKitIdentity, so its sender is proven by the sealing, not written in
/// it. Its bytes are a NamusKitWire envelope, version 1, whose payload is TLV records with LEB128 tags and lengths:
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
///
/// Readers skip tags they don't know, and report a kind they don't know as ``Content/unknown``, so later versions
/// can add both.
struct Event: Sendable, Equatable {
    /// What the event says.
    enum Content: Sendable, Equatable {
        /// A new message.
        case message(Message.Body, replyTo: Message.ID?)
        /// New text for a message the sender wrote.
        case edit(Message.ID, text: String)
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
    /// When the sender sent it, by their clock.
    var date: Date
    /// What it says.
    var content: Content

    /// Whether the recipient sends a delivery receipt for it: for everything but receipts.
    var isAcknowledged: Bool {
        if case .receipt = content { return false }
        return true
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
        writer.append(Tag.date, date)
        switch content {
        case .message(let body, let replyTo):
            writer.append(Tag.kind, Kind.message)
            writer.append(Tag.text, body.text)
            for attachment in body.attachments {
                writer.append(Tag.attachment, attachment.encoded)
            }
            if let replyTo {
                writer.append(Tag.target, replyTo.rawValue)
            }
        case .edit(let target, let text):
            writer.append(Tag.kind, Kind.edit)
            writer.append(Tag.target, target.rawValue)
            writer.append(Tag.text, text)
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
        let bytes: Data
        do {
            bytes = try Self.envelope.encode(writer.encoded(), version: .first)
        } catch {
            throw .malformedPayload
        }
        guard bytes.count <= Self.maximumByteCount else { throw .tooLarge }
        return bytes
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
              let id = try reader.string(Tag.id), Message.ID.isValid(id),
              let date = try reader.date(Tag.date)
        else { throw .malformedPayload }
        let group = try reader.string(Tag.group)
        if let group, !Conversation.ID.isValidGroupID(group) { throw .malformedPayload }

        let content: Content
        switch kind {
        case Kind.message:
            let encodedAttachments = reader.all(Tag.attachment)
            guard encodedAttachments.count <= Self.maximumAttachmentCount else { throw .malformedPayload }
            var attachments: [Attachment] = []
            for encoded in encodedAttachments {
                attachments.append(try Attachment(encoded: encoded))
            }
            let body = Message.Body(text: try reader.string(Tag.text) ?? "", attachments: attachments)
            guard !body.isEmpty else { throw .malformedPayload }
            content = .message(body, replyTo: try Self.messageID(reader, Tag.target, isRequired: false))
        case Kind.edit:
            guard let text = try reader.string(Tag.text), !text.allSatisfy(\.isWhitespace),
                  let target = try Self.messageID(reader, Tag.target, isRequired: true)
            else { throw .malformedPayload }
            content = .edit(target, text: text)
        case Kind.deletion:
            guard let target = try Self.messageID(reader, Tag.target, isRequired: true) else { throw .malformedPayload }
            content = .deletion(target)
        case Kind.reaction:
            guard let target = try Self.messageID(reader, Tag.target, isRequired: true) else { throw .malformedPayload }
            let emoji = try reader.string(Tag.emoji)
            if let emoji, emoji.isEmpty || emoji.utf8.count > Self.maximumEmojiByteCount { throw .malformedPayload }
            content = .reaction(target, emoji: emoji)
        case Kind.receipt:
            let receipt: Outbox.Receipt
            switch try reader.number(Tag.receipt) {
            case 1: receipt = .delivered
            case 2: receipt = .read
            default: throw .malformedPayload
            }
            let encodedIDs = reader.all(Tag.acknowledged)
            guard !encodedIDs.isEmpty, encodedIDs.count <= Self.maximumAcknowledgedCount else {
                throw .malformedPayload
            }
            var ids: [String] = []
            for encoded in encodedIDs {
                let acknowledged = try RecordReader.string(encoded)
                guard Message.ID.isValid(acknowledged) else { throw .malformedPayload }
                ids.append(acknowledged)
            }
            content = .receipt(receipt, ids: ids)
        default:
            content = .unknown(kind: kind)
        }
        self.init(id: id, group: group, date: date, content: content)
    }

    /// The message ID under `tag`; nil when there's none and none is required.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it's required and missing, or isn't a valid ID.
    private static func messageID(
        _ reader: RecordReader,
        _ tag: UInt64,
        isRequired: Bool
    ) throws(MessagingError) -> Message.ID? {
        guard let text = try reader.string(tag) else {
            if isRequired { throw .malformedPayload }
            return nil
        }
        guard let id = Message.ID(validating: text) else { throw .malformedPayload }
        return id
    }
}
