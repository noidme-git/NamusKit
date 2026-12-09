import Foundation
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Receipts between two messengers, Alice's and Bob's, whose outboxes send through transports the test reads, so
/// the test carries each item from one to the other.
@Suite(.timeLimit(.minutes(1)))
struct ReceiptTests {
    /// Alice and Bob, with Alice's message to Bob sent and accepted.
    private struct Setup {
        let alice: Person
        let bob: Person
        let message: Message
        /// The item that carried the message to Bob.
        let item: Outbox.Item
        /// What Alice sends after the message.
        let aliceSent: AsyncStream<Outbox.Item>.Iterator
        /// What Bob sends.
        let bobSent: AsyncStream<Outbox.Item>.Iterator
    }

    private func sentMessage(
        bobPolicy: ReceiptPolicy = ReceiptPolicy(),
        alicePolicy: ReceiptPolicy = ReceiptPolicy()
    ) async throws -> Setup {
        let alice = try await Person.make(isSending: true, receiptPolicy: alicePolicy)
        let bob = try await Person.make(isSending: true, receiptPolicy: bobPolicy)
        var aliceSent = alice.sent.makeAsyncIterator()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        let message = try await alice.messenger.send(Message.Body(text: "Hi Bob"), in: chat.id)
        let item = try await aliceSent.expectNext()
        return Setup(
            alice: alice, bob: bob, message: message, item: item,
            aliceSent: aliceSent, bobSent: bob.sent.makeAsyncIterator()
        )
    }

    /// Waits until the store holds `id` in a state `isDone` accepts, and returns it.
    private func waitForMessage(
        _ id: Message.ID,
        in store: MessageStore,
        until isDone: (Message) -> Bool
    ) async throws -> Message {
        var updates = await store.updates().makeAsyncIterator()
        if let message = try await store.loadMessage(id), isDone(message) { return message }
        while true {
            if case .messagesSaved(let messages, _) = try await updates.expectNext(),
               let message = messages.first(where: { $0.id == id }), isDone(message) {
                return message
            }
        }
    }

    @Test func aMessageGoesFromQueuedToAcceptedToDeliveredToRead() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message
        let item = setup.item
        var bobSent = setup.bobSent
        _ = try await waitForMessage(message.id, in: alice.store) { $0.deliveryState == .accepted }

        guard case .message(let received) = try await bob.messenger.receive(item.payload) else {
            Issue.record("Bob didn't receive the message")
            return
        }
        let delivered = try await alice.messenger.receive(try await bobSent.expectNext().payload)
        #expect(delivered == .receipts([Message(
            id: message.id,
            conversationID: message.conversationID,
            author: message.author,
            direction: .outgoing,
            sentDate: message.sentDate,
            body: message.body,
            deliveryStates: [bob.fingerprint: .delivered]
        )]))

        try await bob.messenger.markRead(in: received.conversationID, through: received.id)
        try await alice.messenger.receive(try await bobSent.expectNext().payload)

        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .read)
        #expect(await alice.outbox.state(of: message.id.rawValue, to: bob.fingerprint.hexEncodedString()) == .read)
    }

    @Test func aReadReceiptBeforeTheDeliveryReceiptStillEndsAtRead() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message
        let read = try bob.seal(Event.receipt(.read, for: [message.id]), to: alice)
        let delivered = try bob.seal(Event.receipt(.delivered, for: [message.id]), to: alice)

        try await alice.messenger.receive(read)
        let late = try await alice.messenger.receive(delivered)

        #expect(late == .receipts([]))
        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .read)
    }

    @Test func aRepeatedReceiptChangesNothing() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message
        let delivered = try bob.seal(Event.receipt(.delivered, for: [message.id]), to: alice)

        let first = try await alice.messenger.receive(delivered)
        let second = try await alice.messenger.receive(delivered)

        guard case .receipts(let changed) = first else {
            Issue.record("Expected receipts")
            return
        }
        #expect(changed.map(\.id) == [message.id])
        #expect(second == .receipts([]))
    }

    @Test func aReceiptFromSomeoneTheMessageDidNotGoToIsIgnored() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let message = setup.message
        let mallory = try await Person.make()
        try await alice.store.save(Conversation(with: mallory.publicIdentity))

        let receipt = try mallory.seal(Event.receipt(.read, for: [message.id]), to: alice)
        let received = try await alice.messenger.receive(receipt)

        #expect(received == .receipts([]))
        #expect(try await alice.store.loadMessage(message.id)?.deliveryState != .read)
    }

    @Test func aReceiptIsNotAnsweredWithAReceipt() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message
        var aliceSent = setup.aliceSent

        try await alice.messenger.receive(bob.seal(Event.receipt(.delivered, for: [message.id]), to: alice))
        // Alice's next item is the one she sends next, not a receipt for the receipt.
        let next = try await alice.messenger.send(Message.Body(text: "Again"), in: message.conversationID)

        #expect(try await aliceSent.expectNext().id == next.id.rawValue)
    }

    @Test func withReadReceiptsOffAndReciprocalOthersReadsCountAsDelivered() async throws {
        let setup = try await sentMessage(alicePolicy: ReceiptPolicy(sendsReadReceipts: false, isReciprocal: true))
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message

        try await alice.messenger.receive(bob.seal(Event.receipt(.read, for: [message.id]), to: alice))

        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .delivered)
    }

    @Test func withReadReceiptsOffButNotReciprocalOthersReadsCount() async throws {
        let setup = try await sentMessage(alicePolicy: ReceiptPolicy(sendsReadReceipts: false, isReciprocal: false))
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message

        try await alice.messenger.receive(bob.seal(Event.receipt(.read, for: [message.id]), to: alice))

        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .read)
    }

    @Test func turningReadReceiptsOffStopsThemFromThenOn() async throws {
        let setup = try await sentMessage()
        let bob = setup.bob
        let item = setup.item
        var bobSent = setup.bobSent
        guard case .message(let received) = try await bob.messenger.receive(item.payload) else {
            Issue.record("Bob didn't receive the message")
            return
        }
        _ = try await bobSent.expectNext() // The delivery receipt.

        await bob.messenger.setReceiptPolicy(ReceiptPolicy(sendsReadReceipts: false))
        try await bob.messenger.markRead(in: received.conversationID, through: received.id)
        let reply = try await bob.messenger.send(Message.Body(text: "Hi Alice"), in: received.conversationID)

        // Bob's next item is his reply: no read receipt went before it.
        #expect(try await bobSent.expectNext().id == reply.id.rawValue)
    }

    @Test func aGroupMessageIsReadOnceEveryMemberReadIt() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = try await Person.make()
        let ben = try await Person.make()
        try await alice.store.save(Conversation(group: "team", participants: [ana.publicIdentity, ben.publicIdentity]))
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))

        try await alice.messenger.receive(ana.seal(Event.receipt(.read, for: [message.id]), to: alice))
        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .queued)

        try await alice.messenger.receive(ben.seal(Event.receipt(.delivered, for: [message.id]), to: alice))
        #expect(try await alice.store.loadMessage(message.id)?.deliveryState == .delivered)

        try await alice.messenger.receive(ben.seal(Event.receipt(.read, for: [message.id]), to: alice))
        let stored = try await alice.store.loadMessage(message.id)
        #expect(stored?.deliveryState == .read)
        #expect(stored?.deliveryStates == [ana.fingerprint: .read, ben.fingerprint: .read])
    }

    @Test func anEditIsAcknowledgedAndLeavesTheOutbox() async throws {
        let setup = try await sentMessage()
        let alice = setup.alice
        let bob = setup.bob
        let message = setup.message
        let item = setup.item
        var aliceSent = setup.aliceSent
        var bobSent = setup.bobSent
        try await bob.messenger.receive(item.payload)
        try await alice.messenger.receive(try await bobSent.expectNext().payload)

        try await alice.messenger.edit(message.id, text: "Hi Bob!")
        let edit = try await aliceSent.expectNext()
        guard case .change(let edited) = try await bob.messenger.receive(edit.payload) else {
            Issue.record("Bob didn't apply the edit")
            return
        }
        #expect(edited.body.text == "Hi Bob!")
        try await alice.messenger.receive(try await bobSent.expectNext().payload)

        #expect(await alice.outbox.state(of: edit.id, to: edit.destination) == .delivered)
    }
}
