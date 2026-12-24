import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitSearch

/// How a message is kept in a NamusKitSearch index, so ``IndexMessageSearch`` finds it again by its key.
///
/// The app's indexer saves a message's ``document(for:)`` as it arrives, changes or goes, and removes its document by
/// ``id(of:)`` once it's removed. A message's document is of kind "message.2", in the container of its conversation's
/// ID, with the message's words as its body and its files' names as keywords. Its ID holds the message's whole key, so
/// two authors who use one message ID in a conversation each keep their own document.
///
/// ```swift
/// if let document = MessageDocument.document(for: message) {
///     try await index.save(document)
/// } else {
///     try await index.remove(MessageDocument.id(of: message.key))
/// }
/// ```
public enum MessageDocument {
    /// The kind of every message's document. Documents of an earlier form, of kind "message", are never found.
    public static let kind = SearchDocument.Kind(rawValue: "message.2")

    /// The document for `message`, or nil when there's nothing in it to find: it was deleted for everyone, or it has
    /// no words and no named files.
    public static func document(for message: MessageRecord) -> SearchDocument? {
        guard !message.isDeleted else { return nil }
        let names = message.body.attachments.compactMap(\.name).filter { $0.contains(where: { !$0.isWhitespace }) }
        let hasWords = message.body.text.contains(where: { !$0.isWhitespace })
        guard hasWords || !names.isEmpty else { return nil }
        return SearchDocument(
            id: id(of: message.key),
            kind: kind,
            container: message.key.conversationID.rawValue,
            body: hasWords ? message.body.text : "",
            keywords: names,
            date: message.sentDate
        )
    }

    /// The ID of the document of the message with `key`: "message.2:" and the key's three parts, each after its length
    /// in bytes of UTF-8.
    public static func id(of key: MessageRecord.Key) -> String {
        prefix + [key.conversationID.rawValue, key.author.rawValue, key.id.rawValue]
            .map { "\($0.utf8.count):\($0)" }
            .joined(separator: " ")
    }

    /// The key of the message a result is the document of; nil for a result that isn't a message's.
    public static func key(of result: SearchResult) -> MessageRecord.Key? {
        guard result.kind == kind, result.id.hasPrefix(prefix) else { return nil }
        let bytes = Array(result.id.utf8.dropFirst(prefix.utf8.count))
        var position = 0
        guard let conversation = field(in: bytes, at: &position).flatMap(ConversationRecord.ID.init(rawValue:)),
              separator(in: bytes, at: &position),
              let author = field(in: bytes, at: &position).flatMap(PersonID.init(rawValue:)),
              separator(in: bytes, at: &position),
              let message = field(in: bytes, at: &position).flatMap(MessageRecord.ID.init(rawValue:)),
              position == bytes.count,
              result.container == conversation.rawValue
        else { return nil }
        return MessageRecord.Key(conversationID: conversation, author: author, id: message)
    }

    /// The messages' documents in `conversations`, or in every conversation when nil.
    public static func filter(in conversations: Set<ConversationRecord.ID>? = nil) -> SearchFilter {
        SearchFilter(kinds: [kind], containers: conversations.map { Set($0.map(\.rawValue)) })
    }

    /// What every message's document ID starts with.
    private static let prefix = "message.2:"

    /// Reads one field at `position` in `bytes`: its length in bytes of UTF-8, written in digits, a colon, and that
    /// many bytes of UTF-8. Moves `position` past it; nil when there's no field there.
    private static func field(in bytes: [UInt8], at position: inout Int) -> String? {
        guard let colon = bytes[position...].firstIndex(of: UInt8(ascii: ":")) else { return nil }
        let digits = bytes[position..<colon]
        guard (1...6).contains(digits.count),
              digits.first != UInt8(ascii: "0"),
              digits.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) })
        else { return nil }
        let length = digits.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
        guard bytes.count - (colon + 1) >= length,
              let text = String(validating: bytes[(colon + 1)..<(colon + 1 + length)], as: UTF8.self)
        else { return nil }
        position = colon + 1 + length
        return text
    }

    /// Reads the space between two fields at `position` in `bytes`, and moves `position` past it; false when there's
    /// none there.
    private static func separator(in bytes: [UInt8], at position: inout Int) -> Bool {
        guard position < bytes.count, bytes[position] == UInt8(ascii: " ") else { return false }
        position += 1
        return true
    }
}
