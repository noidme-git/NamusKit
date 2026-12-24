import Foundation
import NamusKitWire
import Testing
@testable import NamusKitMessaging

// MARK: Subjects

extension EventFormatTests {
    @Test func subjectRoundTrips() throws {
        let order = Conversation.Subject("order:7")
        let message = Event.about(order, .message(Message.Body(text: "Still for sale?"), inReplyTo: nil))
        let reaction = Event.about(order, .reaction(Message.ID("m-1"), emoji: "👍"))

        #expect(try Event(decoding: message.encoded()) == message)
        #expect(try Event(decoding: reaction.encoded()) == reaction)
        // Nothing is written for a conversation about nothing in particular, as before subjects.
        #expect(try !Self.tags(of: Event.message("Hello")).contains(11))
        #expect(try Event(decoding: Self.removing(tag: 11, from: message)).subject == nil)
    }

    @Test func subjectBesideGroupIgnored() throws {
        let subject = TLVRecord(tag: 11, value: Data("order:7".utf8))
        let notASubject = TLVRecord(tag: 11, value: Data())

        let grouped = try Event(decoding: Self.adding([subject], to: Event.message("Hi all", group: "team")))
        // Not even read beside a group, so a later version can give groups subjects of its own.
        let twice = [notASubject, notASubject]
        let unread = try Event(decoding: Self.adding(twice, to: Event.message("Hi", group: "team")))

        #expect(grouped.group == "team")
        #expect(grouped.subject == nil)
        #expect(unread.subject == nil)
    }

    @Test(arguments: [Data(), Data(repeating: 0x73, count: 129), Data([0xFF])])
    func badSubjectMalformed(value: Data) throws {
        let subject = TLVRecord(tag: 11, value: value)
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([subject], to: Event.message("Hello")))
        }
    }

    @Test func twoSubjectsMalformed() throws {
        let subject = TLVRecord(tag: 11, value: Data("order:7".utf8))
        #expect(throws: MessagingError.malformedPayload) {
            try Event(decoding: Self.adding([subject, subject], to: Event.message("Hello")))
        }
    }
}
