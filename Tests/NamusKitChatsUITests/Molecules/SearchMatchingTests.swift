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

    // MARK: Documents

    @Test func aMessageIsADocumentInItsConversation() {
        let message = Sample.incoming("Meet at the north gate", in: chat, from: Cast.ana, at: 9, id: "m1")
        let document = MessageDocument.document(for: message)
        #expect(document == SearchDocument(
            id: "message:\(chat):m1",
            kind: MessageDocument.kind,
            container: chat.description,
            body: "Meet at the north gate",
            date: testStart.addingTimeInterval(9)
        ))
    }

    @Test func filesAreFoundByTheirNames() {
        let files = [
            NamusKitMessaging.Attachment(reference: "a", contentType: "application/pdf", name: "Tickets.pdf"),
            NamusKitMessaging.Attachment(reference: "b", contentType: "image/jpeg"),
            NamusKitMessaging.Attachment(reference: "c", contentType: "image/jpeg", name: " "),
        ]
        let message = Sample.incoming("", in: chat, from: Cast.ana, at: 0, attachments: files)
        let document = MessageDocument.document(for: message)
        #expect(document?.keywords == ["Tickets.pdf"])
        #expect(document?.body == "")
    }

    @Test func aMessageWithNothingToFindHasNoDocument() {
        #expect(MessageDocument.document(for: Sample.incoming(" \n", in: chat, from: Cast.ana, at: 0)) == nil)
        #expect(MessageDocument.document(for: Sample.incoming("x", in: chat, from: Cast.ana, at: 0, isDeleted: true)) == nil)
        let photo = Sample.incoming("", in: chat, from: Cast.ana, at: 0, attachments: [
            NamusKitMessaging.Attachment(reference: "b", contentType: "image/jpeg"),
        ])
        #expect(MessageDocument.document(for: photo) == nil)
    }

    @Test func aResultGivesBackItsConversationAndMessageEvenWithColonsInTheID() throws {
        let message = Sample.incoming("hi", in: chat, from: Cast.ana, at: 0, id: "a:b:c")
        let document = try #require(MessageDocument.document(for: message))
        let result = SearchResult(id: document.id, kind: document.kind, container: document.container, date: document.date)
        let ids = try #require(MessageDocument.ids(of: result))
        #expect(ids.conversation == chat)
        #expect(ids.message.rawValue == "a:b:c")
    }

    @Test func aResultThatIsntAMessagesDocumentGivesNothing() {
        let date = testStart
        #expect(MessageDocument.ids(of: SearchResult(id: "message:\(chat):m", kind: "note", container: chat.description, date: date)) == nil)
        #expect(MessageDocument.ids(of: SearchResult(id: "message:\(chat):m", kind: MessageDocument.kind, date: date)) == nil)
        #expect(MessageDocument.ids(of: SearchResult(id: "message:\(chat):m", kind: MessageDocument.kind, container: "nonsense", date: date)) == nil)
        #expect(MessageDocument.ids(of: SearchResult(id: "message:group:x:m", kind: MessageDocument.kind, container: chat.description, date: date)) == nil)
        #expect(MessageDocument.ids(of: SearchResult(id: "message:\(chat):", kind: MessageDocument.kind, container: chat.description, date: date)) == nil)
    }

    @Test func theFilterCoversMessagesInTheConversationsGiven() {
        #expect(MessageDocument.filter() == SearchFilter(kinds: [MessageDocument.kind]))
        #expect(MessageDocument.filter(in: [chat]) == SearchFilter(kinds: [MessageDocument.kind], containers: [chat.description]))
    }

    // MARK: Matches

    @Test func conversationsMatchByNameInOrderButNotRequests() {
        let rows = [
            row(.group("a"), title: "North gate crew"),
            row(.group("b"), title: "Southside"),
            row(.group("c"), title: "Gate keepers", isRequest: true),
            row(.group("d"), title: "Gateway"),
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
            SearchResult(id: "message:\(chat):m1", kind: MessageDocument.kind, container: chat.description, date: testStart, snippet: snippet),
            SearchResult(id: "message:group:req:m2", kind: MessageDocument.kind, container: "group:req", date: testStart),
            SearchResult(id: "message:group:gone:m3", kind: MessageDocument.kind, container: "group:gone", date: testStart),
            SearchResult(id: "note:1", kind: "note", date: testStart),
        ]
        let matches = SearchMatching.messages(in: results, rows: [chat: known, .group("req"): request])
        #expect(matches == [MessageMatch(messageID: Sample.messageID("m1"), row: known, snippet: snippet, date: testStart)])
        #expect(matches[0].id == MessageMatch.ID(conversationID: chat, messageID: Sample.messageID("m1")))
    }

    @Test func refreshedMatchesTakeTheRowsAsTheyAreNow() {
        let old = row(chat, title: "Ana")
        let renamed = row(chat, title: "Ana B")
        let match = MessageMatch(messageID: Sample.messageID("m1"), row: old, snippet: HighlightedText(text: "x"), date: testStart)
        let gone = MessageMatch(messageID: Sample.messageID("m2"), row: row(.group("gone"), title: "G"), snippet: HighlightedText(text: "y"), date: testStart)
        let refreshed = SearchMatching.refreshed([match, gone], rows: [chat: renamed])
        #expect(refreshed.map(\.row) == [renamed])
        #expect(SearchMatching.refreshed([match], rows: [chat: row(chat, title: "Ana", isRequest: true)]).isEmpty)
    }

    @Test func resultsAreEmptyUntilSomethingIsFound() {
        #expect(InboxSearchResults().isEmpty)
        let match = ConversationMatch(row: row(chat, title: "Ana"), title: HighlightedText(text: "Ana"))
        #expect(!InboxSearchResults(conversations: [match]).isEmpty)
    }
}
