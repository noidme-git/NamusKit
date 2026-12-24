import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitSearch
import NamusKitUI
import Testing
@testable import NamusKitChatsUI

/// The documents messages are indexed as, and how search results become matches.
struct SearchMatchingTests {
    let chat = ConversationRecord.ID.direct(Cast.ana)

    func row(_ id: ConversationRecord.ID, title: String, isRequest: Bool = false) -> InboxRow {
        InboxRow(id: id, summary: ThreadSummary(id: id.rawValue, title: title), isRequest: isRequest)
    }

    func message(_ text: String, id: String? = nil, files: [MessageRecord.Attachment] = []) -> MessageRecord {
        Sample.incoming(text, in: chat, from: Cast.ana, at: 9, id: id, attachments: files)
    }

    func file(_ contentType: String, name: String? = nil) -> MessageRecord.Attachment {
        MessageRecord.Attachment(reference: "ref", contentType: contentType, name: name)
    }

    func key(_ messageID: String, in conversation: ConversationRecord.ID? = nil) -> MessageRecord.Key {
        MessageRecord.Key(conversationID: conversation ?? chat, author: Cast.ana, id: Sample.messageID(messageID))
    }

    /// A result the index could give: a message's document by default.
    func result(
        _ id: String,
        kind: SearchDocument.Kind = MessageDocument.kind,
        in container: String?,
        snippet: HighlightedText = HighlightedText(text: "")
    ) -> SearchResult {
        SearchResult(id: id, kind: kind, container: container, date: testStart, snippet: snippet)
    }

    /// A message match in `row`.
    func match(_ messageID: String, in row: InboxRow) -> MessageMatch {
        MessageMatch(id: key(messageID, in: row.id), row: row, snippet: HighlightedText(text: "x"), date: testStart)
    }

    // MARK: Documents

    @Test func aMessageIsADocumentInItsConversation() {
        let document = MessageDocument.document(for: message("Meet at the north gate", id: "m1"))
        #expect(document == SearchDocument(
            id: "message.2:10:direct:ana 3:ana 2:m1",
            kind: MessageDocument.kind,
            container: chat.rawValue,
            body: "Meet at the north gate",
            date: testStart.addingTimeInterval(9)
        ))
        #expect(MessageDocument.kind.rawValue == "message.2")
    }

    @Test func filesAreFoundByTheirNames() {
        let files = [file("application/pdf", name: "Tickets.pdf"), file("image/jpeg"), file("image/jpeg", name: " ")]
        let document = MessageDocument.document(for: message("", files: files))
        #expect(document?.keywords == ["Tickets.pdf"])
        #expect(document?.body == "")
    }

    @Test func aMessageWithNothingToFindHasNoDocument() {
        #expect(MessageDocument.document(for: message(" \n")) == nil)
        #expect(MessageDocument.document(for: message("", files: [file("image/jpeg")])) == nil)
        let deleted = Sample.incoming("x", in: chat, from: Cast.ana, at: 0, isDeleted: true)
        #expect(MessageDocument.document(for: deleted) == nil)
    }

    /// A key's three parts: its conversation's ID, its author's and its own.
    struct KeyParts: Sendable {
        let conversation: String
        let author: String
        let message: String
    }

    /// Keys whose parts hold what a length or a separator could be mistaken for.
    static let awkwardKeys = [
        KeyParts(conversation: "direct:ana", author: "ana", message: "a:b:c"),
        KeyParts(conversation: "order 42", author: "seller 7", message: "m 1"),
        KeyParts(conversation: "12:x 3:y", author: "1:a", message: "0"),
        KeyParts(conversation: "Ünïcødé 💬", author: "आना", message: "\u{301}accent first"),
        KeyParts(conversation: String(repeating: "c", count: 2_000), author: "a", message: "m")
    ]

    @Test(arguments: awkwardKeys)
    func aResultGivesBackTheWholeKeyWhateverItsPartsHold(parts: KeyParts) {
        let key = MessageRecord.Key(
            conversationID: Sample.conversationID(parts.conversation),
            author: Cast.person(parts.author),
            id: Sample.messageID(parts.message)
        )
        let found = MessageDocument.key(of: result(MessageDocument.id(of: key), in: parts.conversation))
        #expect(found == key)
    }

    @Test func twoAuthorsWithOneMessageIDInAConversationKeepTheirOwnDocuments() throws {
        let fromAna = Sample.incoming("hi", in: chat, from: Cast.ana, at: 1, id: "same")
        let fromBen = Sample.incoming("hi", in: chat, from: Cast.ben, at: 1, id: "same")
        let anas = try #require(MessageDocument.document(for: fromAna))
        let bens = try #require(MessageDocument.document(for: fromBen))
        #expect(anas.id != bens.id)
        #expect(MessageDocument.key(of: result(bens.id, in: bens.container)) == fromBen.key)
    }

    @Test func aResultThatIsntAMessagesDocumentGivesNothing() {
        let id = MessageDocument.id(of: key("m"))
        let container = chat.rawValue
        #expect(MessageDocument.key(of: result(id, in: container)) == key("m"))
        #expect(MessageDocument.key(of: result(id, kind: "note", in: container)) == nil)
        #expect(MessageDocument.key(of: result(id, kind: "message", in: container)) == nil, "An earlier form")
        #expect(MessageDocument.key(of: result(id, in: nil)) == nil)
        #expect(MessageDocument.key(of: result(id, in: "group:other")) == nil)
        #expect(MessageDocument.key(of: result(id + " ", in: container)) == nil)
        #expect(MessageDocument.key(of: result(String(id.dropLast()), in: container)) == nil)
        let malformed = [
            "message:\(chat):m",
            "message.2:",
            "message.2:10:direct:ana 3:ana",
            "message.2:010:direct:ana 3:ana 1:m",
            "message.2:10:direct:ana3:ana 1:m",
            "message.2:10:direct:ana 3:ana 9:m",
            "message.2:10:direct:ana 0: 1:m",
            "message.2:10:direct:ana 3:ana 1:m 1:x",
            "message.2:-1:direct:ana 3:ana 1:m",
            "message.2:9999999:direct:ana 3:ana 1:m"
        ]
        for text in malformed {
            #expect(MessageDocument.key(of: result(text, in: container)) == nil, "\(text)")
        }
    }

    @Test func aLengthThatSplitsACharacterGivesNothing() {
        let id = "message.2:10:direct:ana 3:ana 1:\u{E9}x"
        #expect(MessageDocument.key(of: result(id, in: chat.rawValue)) == nil)
    }

    @Test func theFilterCoversMessagesInTheConversationsGiven() {
        #expect(MessageDocument.filter() == SearchFilter(kinds: [MessageDocument.kind]))
        let inChat = SearchFilter(kinds: [MessageDocument.kind], containers: [chat.rawValue])
        #expect(MessageDocument.filter(in: [chat]) == inChat)
    }

    // MARK: Matches

    @Test func conversationsMatchByNameInOrderButNotRequests() {
        let rows = [
            row(.group("a"), title: "North gate crew"),
            row(.group("b"), title: "Southside"),
            row(.group("c"), title: "Gate keepers", isRequest: true),
            row(.group("d"), title: "Gateway")
        ]
        let matches = SearchMatching.conversations(in: rows, matching: SearchQuery("gate"))
        #expect(matches.map(\.id) == [.group("a"), .group("d")])
        #expect(matches[0].title.text == "North gate crew")
        #expect(matches[0].title.highlights == [6..<10])
    }

    @Test func messagesMatchWithTheirConversationsRowsAndLeaveOutTheRest() {
        let known = row(chat, title: "Ana")
        let request = row(.group("req"), title: "Stranger", isRequest: true)
        let snippet = HighlightedText(text: "north gate", highlights: [6..<10])
        let results = [
            MessageSearchResult(key: key("m1"), snippet: snippet, date: testStart),
            MessageSearchResult(key: key("m2", in: .group("req")), snippet: snippet, date: testStart),
            MessageSearchResult(key: key("m3", in: .group("gone")), snippet: snippet, date: testStart)
        ]
        let matches = SearchMatching.messages(in: results, rows: [chat: known, .group("req"): request])
        #expect(matches == [MessageMatch(id: key("m1"), row: known, snippet: snippet, date: testStart)])
        #expect(matches[0].id == key("m1"))
    }

    @Test func refreshedMatchesTakeTheRowsAsTheyAreNow() {
        let renamed = row(chat, title: "Ana B")
        let matches = [match("m1", in: row(chat, title: "Ana")), match("m2", in: row(.group("gone"), title: "G"))]
        #expect(SearchMatching.refreshed(matches, rows: [chat: renamed]).map(\.row) == [renamed])
        let nowARequest = row(chat, title: "Ana", isRequest: true)
        #expect(SearchMatching.refreshed(matches, rows: [chat: nowARequest]).isEmpty)
    }

    @Test func resultsAreEmptyUntilSomethingIsFound() {
        #expect(InboxSearchResults().isEmpty)
        let match = ConversationMatch(row: row(chat, title: "Ana"), title: HighlightedText(text: "Ana"))
        #expect(!InboxSearchResults(conversations: [match]).isEmpty)
    }
}
