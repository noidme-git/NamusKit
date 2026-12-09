import Foundation
import NamusKitMessaging
import NamusKitSearch

/// How a message is kept in a search index: the document a ``MessageIndexer`` saves for it, and how an
/// ``InboxModel`` finds the message again from a result.
///
/// A message's document is of kind "message", in the container of its conversation's ID as text, with the message's
/// words as its body and its files' names as keywords. Its ID is "message:", the conversation's ID, ":" and the
/// message's ID, unique in the index as long as no two authors in one conversation use the same message ID, which
/// only a misbehaving sender does.
enum MessageDocument {
    /// The kind of every message's document.
    static let kind = SearchDocument.Kind(rawValue: "message")

    /// The ID of the document for the message `message` in `conversation`.
    static func id(_ message: Message.ID, in conversation: Conversation.ID) -> String {
        "\(prefix(for: conversation))\(message.rawValue)"
    }

    /// The ID of `message`'s document.
    static func id(of message: Message) -> String {
        id(message.id, in: message.conversationID)
    }

    /// The document for `message`, or nil when there's nothing in it to find: it was deleted for everyone, or it has
    /// no words and no named files.
    static func document(for message: Message) -> SearchDocument? {
        guard !message.isDeleted else { return nil }
        let names = message.body.attachments.compactMap(\.name).filter { $0.contains(where: { !$0.isWhitespace }) }
        let hasWords = message.body.text.contains(where: { !$0.isWhitespace })
        guard hasWords || !names.isEmpty else { return nil }
        return SearchDocument(
            id: id(of: message),
            kind: kind,
            container: message.conversationID.description,
            body: hasWords ? message.body.text : "",
            keywords: names,
            date: message.sentDate
        )
    }

    /// The conversation and the message a result is the document of; nil for a result that isn't a message's.
    static func ids(of result: SearchResult) -> (conversation: Conversation.ID, message: Message.ID)? {
        guard result.kind == kind,
              let container = result.container,
              let conversation = Conversation.ID(container)
        else { return nil }
        let prefix = prefix(for: conversation)
        guard result.id.hasPrefix(prefix),
              let message = Message.ID(rawValue: String(result.id.dropFirst(prefix.count)))
        else { return nil }
        return (conversation, message)
    }

    /// The messages' documents in `conversations`, or in every conversation when nil.
    static func filter(in conversations: Set<Conversation.ID>? = nil) -> SearchFilter {
        SearchFilter(kinds: [kind], containers: conversations.map { Set($0.map(\.description)) })
    }

    /// What every ID of a document in `conversation` starts with.
    private static func prefix(for conversation: Conversation.ID) -> String {
        "message:\(conversation.description):"
    }
}
