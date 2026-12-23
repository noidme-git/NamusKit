import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Subjects

extension ConversationTests {
    @Test func aboutIDRoundTripsWithColonsInSubject() throws {
        let person = Identity().fingerprint
        let id = Conversation.ID.about(Conversation.Subject("order:7:blue"), with: person)

        #expect(id.description == "about:\(person.hexEncodedString()):order:7:blue")
        #expect(Conversation.ID(id.description) == id)
        #expect(id.kind == .direct)
    }

    @Test func subjectLimits() throws {
        let hex = Identity().fingerprint.hexEncodedString()

        #expect(Conversation.Subject(rawValue: "") == nil)
        #expect(Conversation.Subject(rawValue: String(repeating: "s", count: 128)) != nil)
        #expect(Conversation.Subject(rawValue: String(repeating: "s", count: 129)) == nil)
        // Bytes of UTF-8 count, not characters.
        #expect(Conversation.Subject(rawValue: String(repeating: "é", count: 65)) == nil)
        for text in ["about:\(hex):", "about:\(hex)", "about:\(hex);s", "about:abc:s", "about::s"] {
            #expect(Conversation.ID(text) == nil, "\(text)")
        }
        // It's coded as its bare text, checked as it's made.
        let coded = try JSONEncoder().encode([Conversation.Subject("order:7")])
        #expect(String(bytes: coded, encoding: .utf8) == #"["order:7"]"#)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([Conversation.Subject].self, from: Data(#"[""]"#.utf8))
        }
    }

    @Test func personAndSubjectOfEachID() {
        let person = Identity().publicIdentity
        let order = Conversation.Subject("order:7")

        #expect(Conversation.ID.direct(person.fingerprint).person == person.fingerprint)
        #expect(Conversation.ID.direct(person.fingerprint).subject == nil)
        #expect(Conversation.ID.about(order, with: person.fingerprint).person == person.fingerprint)
        #expect(Conversation.ID.about(order, with: person.fingerprint).subject == order)
        #expect(Conversation.ID.group("team").person == nil)
        #expect(Conversation.ID.group("team").subject == nil)

        let thread = Conversation(with: person, about: order)
        #expect(thread.id == .about(order, with: person.fingerprint))
        #expect(thread.subject == order)
        #expect(thread.person == person)
        #expect(thread.kind == .direct)
        #expect(thread.isValid)
        #expect(Conversation(with: person).subject == nil)
    }
}
