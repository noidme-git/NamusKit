import NamusKitCore
import NamusKitIdentity

/// Where a messenger looks for a message an event names: in the conversation the event is filed in, or, for one from
/// an earlier version of this kit, which names no subject, in every conversation with its sender.
enum MessageScope: Sendable, Hashable {
    /// One conversation.
    case conversation(Conversation.ID)
    /// Every conversation with the person with this fingerprint: the one with them, and the threads about a subject.
    case person(Fingerprint)

    /// The condition that the conversation IDs in `column` are in the scope, with its values.
    ///
    /// A person's threads are a range of IDs, from their subjects' common prefix up to that prefix's next value, so
    /// the condition reads them from the column's index, comparing text by its bytes as SQLite does.
    func condition(on column: String) -> (sql: String, values: [SQLiteValue]) {
        switch self {
        case .conversation(let id):
            return ("\(column) = ?", [.text(id.description)])
        case .person(let person):
            let prefix = Conversation.ID.subjectsPrefix(of: person)
            // The prefix ends in ":", and ";" is the next value.
            let end = String(prefix.dropLast()) + ";"
            return (
                "(\(column) = ? OR (\(column) >= ? AND \(column) < ?))",
                [.text(Conversation.ID.direct(person).description), .text(prefix), .text(end)]
            )
        }
    }

    /// The person's own conversation, which comes first among theirs.
    var firstConversationID: Conversation.ID {
        switch self {
        case .conversation(let id): id
        case .person(let person): .direct(person)
        }
    }
}
