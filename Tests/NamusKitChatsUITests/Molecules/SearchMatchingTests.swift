import Foundation
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSearch
import NamusKitUI
import Testing
@testable import NamusKitChatsUI

/// The documents messages are indexed as, and how search results become matches.
struct SearchMatchingTests {
    let chat = Conversation.ID.direct(Cast.ana.fingerprint)

    func row(_ id: Conversation.ID, title: String, isRequest: Bool = false) -> InboxRow {
        InboxRow(id: id, summary: ThreadSummary(id: id.description, title: title), isRequest: isRequest)
    }

    func message(_ text: String, id: String? = nil, files: [NamusKitMessaging.Attachment] = []) -> Message {
        Sample.incoming(text, in: chat, from: Cast.ana, at: 9, id: id, attachments: files)
    }

    func file(_ contentType: String, name: String? = nil) -> NamusKitMessaging.Attachment {
        NamusKitMessaging.Attachment(reference: "ref", contentType: contentType, name: name)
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
        let snippet = HighlightedText(text: "x")
        return MessageMatch(messageID: Sample.messageID(messageID), row: row, snippet: snippet, date: testStart)
    }

    // MARK: Documents

    @Test func aMessageIsADocumentInItsConversation() {
        let document = MessageDocument.document(for: message("Meet at the north gate", id: "m1"))
        #expect(document == SearchDocument(
            id: "message:\(chat):m1",
            kind: MessageDocument.kind,
            container: chat.description,
            body: "Meet at the north gate",
            date: testStart.addingTimeInterval(9)
        ))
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

    @Test func aResultGivesBackItsConversationAndMessageEvenWithColonsInTheID() throws {
        let document = try #require(MessageDocument.document(for: message("hi", id: "a:b:c")))
        let ids = try #require(MessageDocument.ids(of: result(document.id, in: document.container)))
        #expect(ids.conversation == chat)
        #expect(ids.message.rawValue == "a:b:c")
    }

    @Test func aResultThatIsntAMessagesDocumentGivesNothing() {
        let id = "message:\(chat):m"
        #expect(MessageDocument.ids(of: result(id, kind: "note", in: chat.description)) == nil)
        #expect(MessageDocument.ids(of: result(id, in: nil)) == nil)
        #expect(MessageDocument.ids(of: result(id, in: "nonsense")) == nil)
        #expect(MessageDocument.ids(of: result("message:group:x:m", in: chat.description)) == nil)
        #expect(MessageDocument.ids(of: result("message:\(chat):", in: chat.description)) == nil)
    }

    @Test func theFilterCoversMessagesInTheConversationsGiven() {
        #expect(MessageDocument.filter() == SearchFilter(kinds: [MessageDocument.kind]))
        let inChat = SearchFilter(kinds: [MessageDocument.kind], containers: [chat.description])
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
            result("message:\(chat):m1", in: chat.description, snippet: snippet),
            result("message:group:req:m2", in: "group:req"),
            result("message:group:gone:m3", in: "group:gone"),
            result("note:1", kind: "note", in: nil)
        ]
        let matches = SearchMatching.messages(in: results, rows: [chat: known, .group("req"): request])
        let expected = MessageMatch(messageID: Sample.messageID("m1"), row: known, snippet: snippet, date: testStart)
        #expect(matches == [expected])
        #expect(matches[0].id == MessageMatch.ID(conversationID: chat, messageID: Sample.messageID("m1")))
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
