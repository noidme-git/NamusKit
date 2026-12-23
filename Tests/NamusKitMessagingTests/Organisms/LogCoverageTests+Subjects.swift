import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: - Subjects

extension LogCoverageTests {
    @Test func aMessengerLogsWhetherAConversationIsAboutASubjectButNeverTheSubject() async throws {
        let bob = try await loggedPerson(filing: .perSubject)
        let alice = Identity()
        let subject = Conversation.Subject("zebra-order")
        let question = Event.about(subject, .message(Message.Body(text: "zebra?"), inReplyTo: nil))
        _ = try await bob.messenger.receive(question.sealed(from: alice, to: bob.publicIdentity))
        let carol = Identity().publicIdentity
        _ = try await bob.messenger.conversation(with: carol, about: subject)
        let thread = Conversation.ID.about(subject, with: alice.fingerprint)
        try await bob.messenger.acceptRequest(thread)
        let perPerson = try await loggedPerson()
        await #expect(throws: MessagingError.invalidConversation) {
            try await perPerson.messenger.conversation(with: alice.publicIdentity, about: subject)
        }

        let category = "messaging"
        expectEntry(.info, category, """
            \(token(alice.fingerprint)) started a conversation, as a request false, about a subject true
            """)
        expectEntry(.info, category, "Started the conversation with \(token(carol.fingerprint)), about a subject true")
        expectEntry(.debug, category, "No conversation with the person of \(token(thread)) is a request")
        expectEntry(.warning, category, """
            Couldn't start the conversation with \(token(alice.fingerprint)): MessagingError.invalidConversation
            """)
        expectNothingPersonal()
    }
}
