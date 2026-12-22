import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Parts

extension MessengerChangeTests {
    @Test func editReplacesTextAndPart() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make(now: now)
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let message = try await alice.messenger.send(Message.Body(text: "Offered 500", part: .offer(5)), in: chat.id)
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)
        now.advance(by: 60)

        let edited = try await alice.messenger.edit(message.key, text: "Offered 450", part: .offer(version: 2, 4))

        let expected = Message.Body(text: "Offered 450", part: .offer(version: 2, 4))
        #expect(edited.body == expected)
        let item = try await sent.expectNext()
        #expect(try open(item, by: bob).event.content == .edit(message.id, text: "Offered 450", part: expected.part))
        _ = try await bob.messenger.receive(item.payload)
        let theirs = message.id.key(in: .direct(alice.fingerprint), by: alice.fingerprint)
        #expect(try await bob.store.loadMessage(theirs)?.body == expected)

        // Nil takes the part away, for everyone.
        now.advance(by: 60)
        let plain = try await alice.messenger.edit(message.key, text: "No offer after all", part: nil)
        #expect(plain.body == Message.Body(text: "No offer after all"))
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)
        #expect(try await bob.store.loadMessage(theirs)?.body == Message.Body(text: "No offer after all"))
    }

    @Test func editTextKeepsPart() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let message = try await alice.messenger.send(Message.Body(text: "Offered 500", part: .offer(5)), in: chat.id)
        _ = try await sent.expectNext()
        now.advance(by: 60)

        let edited = try await alice.messenger.edit(message.key, text: "Offered 500, collected today")

        #expect(edited.body == Message.Body(text: "Offered 500, collected today", part: .offer(5)))
        // The edit carries the part, so readers that know parts keep it as well.
        let (event, _) = try open(try await sent.expectNext(), by: bob)
        #expect(event.content == .edit(message.id, text: "Offered 500, collected today", part: .offer(5)))
    }

    @Test func deletionClearsPart() async throws {
        let alice = try await Person.make(isSending: true)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let message = try await alice.messenger.send(Message.Body(text: "Offered 500", part: .offer(5)), in: chat.id)
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)

        let deleted = try await alice.messenger.delete(message.key)
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)

        #expect(deleted.body.part == nil)
        let theirs = try #require(
            try await bob.store.loadMessage(message.id.key(in: .direct(alice.fingerprint), by: alice.fingerprint))
        )
        #expect(theirs.isDeleted)
        #expect(theirs.body.part == nil)
    }
}
