import Foundation
import NamusKitChatUI
import NamusKitCore
import Testing

/// The records' identifiers take the one shape every kit's do: text, checked once by where it goes, and coded as it
/// is. A conversation's and a message's are kept on this device and hold any text but the empty one; a subject travels
/// with each message, so it holds 1 to 128 bytes of UTF-8.
struct RecordIdentifierTests {
    /// Text of `byteCount` bytes of UTF-8, one byte to a character.
    func text(byteCount: Int) -> String {
        String(repeating: "a", count: byteCount)
    }

    // MARK: A conversation's

    @Test("A conversation's identifier refuses empty text and takes any other")
    func conversationIDs() {
        #expect(ConversationRecord.ID(rawValue: "") == nil)
        #expect(ConversationRecord.ID(rawValue: "c-1")?.rawValue == "c-1")
        #expect(ConversationRecord.ID(rawValue: " ")?.rawValue == " ")
    }

    @Test("A conversation's identifier has room for one about a subject: a person's key and the subject's identifier")
    func conversationAboutASubject() throws {
        let key = String(repeating: "0f", count: 32)
        let subject = text(byteCount: 128)
        let id = try #require(ConversationRecord.ID(rawValue: "about:\(key):\(subject)"))
        #expect(id.rawValue.utf8.count == 199)
        #expect(id.description == id.rawValue)
    }

    // MARK: A message's

    @Test("A message's identifier refuses empty text, and a new one is random")
    func messageIDs() {
        #expect(MessageRecord.ID(rawValue: "") == nil)
        #expect(MessageRecord.ID(rawValue: text(byteCount: 4_096)) != nil)
        let made = MessageRecord.ID()
        #expect(made.rawValue.isEmpty == false)
        #expect(made != MessageRecord.ID())
    }

    @Test("A message is named by its conversation, its author and its identifier: two authors may use one identifier")
    func keys() throws {
        let chat = try #require(ConversationRecord.ID(rawValue: "c-1"))
        let asha = try #require(PersonID(rawValue: "u-7"))
        let ravi = try #require(PersonID(rawValue: "u-8"))
        let id = try #require(MessageRecord.ID(rawValue: "m-1"))
        let ashas = MessageRecord.Key(conversationID: chat, author: asha, id: id)
        #expect(ashas == MessageRecord.Key(conversationID: chat, author: asha, id: id))
        #expect(ashas != MessageRecord.Key(conversationID: chat, author: ravi, id: id))
        #expect(Set([ashas, MessageRecord.Key(conversationID: chat, author: ravi, id: id)]).count == 2)
    }

    @Test("Two keys never share a description, however their parts' text runs together")
    func keyDescriptions() throws {
        func key(_ conversation: String, _ author: String, _ id: String) throws -> MessageRecord.Key {
            MessageRecord.Key(
                conversationID: try #require(ConversationRecord.ID(rawValue: conversation)),
                author: try #require(PersonID(rawValue: author)),
                id: try #require(MessageRecord.ID(rawValue: id))
            )
        }
        let first = try key("a:b", "c", "d")
        let second = try key("a", "b:c", "d")
        let third = try key("a", "b", "c:d")
        #expect(Set([first.description, second.description, third.description]).count == 3)
        #expect(first.description == (try key("a:b", "c", "d")).description)
    }

    // MARK: A subject's

    @Test("A subject holds 1 to 128 bytes of UTF-8", arguments: [1, 64, 128])
    func subjectsAdmitted(byteCount: Int) {
        #expect(ConversationRecord.Subject(rawValue: text(byteCount: byteCount)) != nil)
    }

    @Test("A subject is refused when empty or longer than 128 bytes", arguments: [0, 129])
    func subjectsRefused(byteCount: Int) {
        #expect(ConversationRecord.Subject(rawValue: text(byteCount: byteCount)) == nil)
    }

    @Test("A subject's limit counts bytes of UTF-8, not characters")
    func subjectCountsBytes() {
        // "€" is three bytes of UTF-8: 42 of them fit in 128 bytes, and 43 don't.
        #expect(ConversationRecord.Subject(rawValue: String(repeating: "€", count: 42)) != nil)
        #expect(ConversationRecord.Subject(rawValue: String(repeating: "€", count: 43)) == nil)
    }

    // MARK: Coding

    @Test("Identifiers code as their bare text, and text their type refuses doesn't decode")
    func coding() throws {
        let id = try #require(ConversationRecord.ID(rawValue: "c-1"))
        #expect(try JSONEncoder().encode(id) == Data(#""c-1""#.utf8))
        #expect(try JSONDecoder().decode(ConversationRecord.ID.self, from: Data(#""c-1""#.utf8)) == id)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(MessageRecord.ID.self, from: Data(#""""#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ConversationRecord.Subject.self, from: Data("\"\(text(byteCount: 129))\"".utf8))
        }
    }

    @Test("Values kept by conversation code as an object keyed by its identifier")
    func keyedByConversation() throws {
        let id = try #require(ConversationRecord.ID(rawValue: "c-1"))
        let encoded = try JSONEncoder().encode([id: 3])
        #expect(String(decoding: encoded, as: UTF8.self) == #"{"c-1":3}"#)
        #expect(try JSONDecoder().decode([ConversationRecord.ID: Int].self, from: encoded) == [id: 3])
    }
}

/// The records hold what the screens read, with the defaults an app leaves out.
struct RecordTests {
    @Test("A message is placed by its sent date until the app gives it a place in history of its own")
    func historyDateDefaultsToSentDate() throws {
        let key = MessageRecord.Key(
            conversationID: try #require(ConversationRecord.ID(rawValue: "c-1")),
            author: try #require(PersonID(rawValue: "u-7")),
            id: try #require(MessageRecord.ID(rawValue: "m-1"))
        )
        let sent = Date(timeIntervalSince1970: 1_000)
        let placed = MessageRecord(key: key, direction: .incoming, sentDate: sent, body: MessageRecord.Body(text: "Hi"))
        #expect(placed.historyDate == sent)
        let filed = Date(timeIntervalSince1970: 2_000)
        let later = MessageRecord(
            key: key,
            direction: .incoming,
            sentDate: sent,
            historyDate: filed,
            body: MessageRecord.Body(text: "Hi")
        )
        #expect(later.historyDate == filed)
        #expect(later.sentDate == sent)
    }

    @Test("A body is empty with nothing but white space: no files and no part")
    func emptyBodies() {
        let photo = MessageRecord.Attachment(reference: "p", contentType: "image/jpeg")
        let part = MessageRecord.Part(kind: "offer", version: 1, payload: Data([1]))
        #expect(MessageRecord.Body(text: " \n").isEmpty)
        #expect(MessageRecord.Body(text: "Hi").isEmpty == false)
        #expect(MessageRecord.Body(text: "", attachments: [photo]).isEmpty == false)
        #expect(MessageRecord.Body(text: "", part: part).isEmpty == false)
    }
}
