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

// MARK: Offers

extension MessengerChangeTests {
    @Test func offerStepCantBeEdited() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let opening = try #require(Message.Offer(id: Message.Offer.ID(), step: .make, amount: 500, currencyCode: "EUR"))
        let lower = try #require(Message.Offer(id: opening.id, step: .make, amount: 450, currencyCode: "EUR"))
        let step = try await alice.messenger.send(Message.Body(text: "Offered 500", part: opening.part()), in: chat.id)
        let plain = try await alice.messenger.send(Message.Body(text: "Hello"), in: chat.id)
        _ = try await sent.expectNext()
        _ = try await sent.expectNext()
        now.advance(by: 60)

        // A step is answered or withdrawn, never changed: not its text, nor its part, nor taken out of it.
        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.edit(step.key, text: "Offered 500, collected today")
        }
        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.edit(step.key, text: "Offered 450", part: lower.part())
        }
        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.edit(step.key, text: "No offer after all", part: nil)
        }
        // Nor does an edit make a message a step.
        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.edit(plain.key, text: "Offered 450", part: lower.part())
        }

        #expect(try await alice.store.loadMessage(step.key)?.body == step.body)
        #expect(try await alice.store.loadMessage(plain.key)?.body == plain.body)
        // None of them went out: what goes next is the withdrawal that ends the offer.
        let withdrawal = try #require(
            Message.Offer(id: opening.id, step: .withdraw, amount: nil, currencyCode: "EUR")
        )
        let ending = try await alice.messenger.send(
            Message.Body(text: "Withdrew the offer", part: withdrawal.part()), in: chat.id
        )
        #expect(try open(try await sent.expectNext(), by: bob).event.id == ending.id.rawValue)
    }

    @Test func offerStepsAreOfTheKindTheAppNames() async throws {
        let bid = try #require(Message.Part.Kind(rawValue: "com.example.bid"))
        let now = TestNow()
        let alice = try await Person.make(offerKind: bid, now: now)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        let opening = try #require(Message.Offer(id: Message.Offer.ID(), step: .make, amount: 500, currencyCode: "EUR"))
        let step = try await alice.messenger.send(
            Message.Body(text: "Offered 500", part: opening.part(kind: bid)), in: chat.id
        )
        let othersKind = try await alice.messenger.send(
            Message.Body(text: "Offered 500", part: opening.part()), in: chat.id
        )
        now.advance(by: 60)

        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.edit(step.key, text: "Offered 450")
        }
        // To this messenger, a part of the kit's kind is one the app defines, edited like any other.
        let edited = try await alice.messenger.edit(othersKind.key, text: "Offered 500, collected today")
        #expect(edited.body == Message.Body(text: "Offered 500, collected today", part: opening.part()))
    }

    @Test func aReceivedEditOfAnOfferStepIsRefused() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make(now: now)
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let opening = try #require(Message.Offer(id: Message.Offer.ID(), step: .make, amount: 500, currencyCode: "EUR"))
        let lower = try #require(Message.Offer(id: opening.id, step: .make, amount: 450, currencyCode: "EUR"))
        let step = try await alice.messenger.send(Message.Body(text: "Offered 500", part: opening.part()), in: chat.id)
        let plain = try await alice.messenger.send(Message.Body(text: "Hello"), in: chat.id)
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)
        _ = try await bob.messenger.receive(try await sent.expectNext().payload)
        now.advance(by: 60)

        // A sender that changes a step anyway, or makes a message one, changes nothing here.
        for edit in [
            Event.change(.edit(step.id, text: "Offered 450", part: lower.part()), date: at(60)),
            Event.change(.edit(step.id, text: "Offered 500, collected today", part: opening.part()), date: at(60)),
            Event.change(.edit(plain.id, text: "Offered 450", part: lower.part()), date: at(60)),
        ] {
            await #expect(throws: MessagingError.notEditable) {
                try await bob.messenger.receive(try alice.seal(edit, to: bob))
            }
        }

        let theirs = Conversation.ID.direct(alice.fingerprint)
        #expect(try await bob.store.loadMessage(step.id.key(in: theirs, by: alice.fingerprint))?.body == step.body)
        #expect(try await bob.store.loadMessage(plain.id.key(in: theirs, by: alice.fingerprint))?.body == plain.body)
    }
}
