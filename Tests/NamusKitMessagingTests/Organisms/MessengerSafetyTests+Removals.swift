import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Removed messages

extension MessengerSafetyTests {
    /// The key of `event`, a message to Bob alone from `sender`, or from Alice.
    private func key(of event: Event, from sender: Identity? = nil) -> Message.Key {
        let author = (sender ?? alice).fingerprint
        return Message.ID(event.id).key(in: .direct(author), by: author)
    }

    @Test func aMessageThatArrivesAgainAfterItsConversationWasRemovedStaysOut() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event.message("Old news", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        _ = try await nextReceipt(&sent)
        try await bob.messenger.removeConversation(.direct(alice.fingerprint))
        // A messenger that doesn't remember the event, as after a relaunch: the store alone keeps it out.
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        let again = try await fresh.receive(sealed(event, to: bob))

        #expect(again == .duplicate)
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
        // Answered, so Alice's outbox stops sending it.
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
    }

    @Test func aMessageThatArrivesAgainAfterItWasRemovedStaysOut() async throws {
        let bob = try await makeBob()
        let event = Event.message("Delete me here", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeMessage(key(of: event))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).isEmpty)
    }

    @Test func replayOfRetentionRemovedStaysOutAnswered() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let old = Event.message("Last month", date: at(10))
        try await bob.messenger.receive(sealed(old, to: bob))
        _ = try await nextReceipt(&sent)
        now.advance(by: 60)
        try await bob.messenger.removeMessages(before: now.now)
        // A messenger that doesn't remember the event, as after a relaunch: the store alone keeps it out.
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(old, to: bob)) == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).isEmpty)
        // Answered, so Alice's outbox stops sending it.
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [old.id]))
    }

    @Test func retentionByArrival() async throws {
        let bob = try await makeBob()
        let tenDaysAgo = now.now.addingTimeInterval(-10 * 86_400)
        let late = Event.message("Sent ten days ago", date: tenDaysAgo)
        try await bob.messenger.receive(sealed(late, to: bob))

        let removed = try await bob.messenger.removeMessages(before: now.now.addingTimeInterval(-7 * 86_400))

        #expect(removed == 0)
        let history = try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10)
        #expect(history.map(\.body.text) == ["Sent ten days ago"])
        #expect(history.first?.sentDate == tenDaysAgo)
    }

    @Test func clearedChatTakesLaterReplyAndAnswersIt() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        try await bob.messenger.receive(sealed(.message("Lunch?", date: at(900)), to: bob))
        _ = try await nextReceipt(&sent)
        let chat = Conversation.ID.direct(alice.fingerprint)
        now.advance(by: 60)
        #expect(try await bob.messenger.removeMessages(before: now.now, in: chat) == 1)
        now.advance(by: 60)
        // Sent before the chat was cleared, it arrives after: over a slow link, or from a clock behind Bob's.
        let reply = Event.message("Yes, at one", date: at(950))

        let arrival = try await bob.messenger.receive(sealed(reply, to: bob))

        guard case .message(let message) = arrival else {
            Issue.record("Expected the reply, got \(arrival)")
            return
        }
        #expect(message.body.text == "Yes, at one")
        #expect(try await bob.store.loadMessages(in: chat, limit: 10).map(\.body.text) == ["Yes, at one"])
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [reply.id]))
    }

    @Test func arrivalBeforeFutureCutoffUnanswered() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now)
        try await bob.messenger.removeMessages(before: now.now.addingTimeInterval(3_600))

        let early = try await bob.messenger.receive(sealed(.message("Too soon", date: now.now), to: bob))

        #expect(early == .duplicate)
        #expect(await bob.messenger.receiptItems.isEmpty)
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }

    @Test func messageSentAfterFutureCutoffIsKept() async throws {
        let bob = try await makeBob()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity)
        // As an app clears a chat: everything before a date that hasn't come yet.
        try await bob.messenger.removeMessages(before: .distantFuture, in: chat.id)

        let sent = try await bob.messenger.send(Message.Body(text: "Starting afresh"), in: chat.id)

        #expect(try await bob.store.loadMessage(sent.key) != nil)
        #expect(try await bob.store.loadMessages(in: chat.id, limit: 10).map(\.body.text) == ["Starting afresh"])
    }

    @Test func removalsAreForgottenOnceCopiesCanNoLongerArrive() async throws {
        let bob = try await makeBob()
        let event = Event.message("Gone", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeMessage(key(of: event))
        now.advance(by: MessageStore.removalMemory + 1)

        // Another removal makes the store forget the old one.
        let other = Event.message("Also gone", date: now.now)
        try await bob.messenger.receive(sealed(other, to: bob))
        try await bob.messenger.removeMessage(key(of: other))

        #expect(try await bob.store.rememberedRemovalCount() == 1)
    }

    @Test func aRemovedMessageReplayedOnceItsRemovalIsForgottenStaysOut() async throws {
        let bob = try await makeBob()
        let event = Event.message("Delete me here", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeMessage(key(of: event))
        now.advance(by: MessageStore.removalMemory + 1)
        let other = Event.message("Also gone", date: now.now)
        try await bob.messenger.receive(sealed(other, to: bob))
        try await bob.messenger.removeMessage(key(of: other))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        // A stored copy of the sealed data, sent again: older than any removal the store remembers.
        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).isEmpty)
    }

    @Test func aMessageSentBeforeRemovalsAreRememberedStaysOutUnanswered() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now)
        let sentDate = now.now.addingTimeInterval(-MessageStore.removalMemory - 86_400)
        let old = Event.message("From a clock weeks behind", date: sentDate)

        #expect(try await bob.messenger.receive(sealed(old, to: bob)) == .duplicate)

        // Answered, it would show its sender as delivered; unanswered, their outbox fails it where they see it.
        #expect(await bob.messenger.receiptItems.isEmpty)
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }

    @Test func aRemovedConversationStaysOutWhenAnOldMessageIsReplayedOnceItsRemovalIsForgotten() async throws {
        let bob = try await makeBob()
        let event = Event.message("Old news", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeConversation(.direct(alice.fingerprint))
        now.advance(by: MessageStore.removalMemory + 1)
        // Another removal makes the store forget the old one.
        let other = Event.message("Also gone", date: now.now)
        try await bob.messenger.receive(sealed(other, from: mallory, to: bob))
        try await bob.messenger.removeMessage(key(of: other, from: mallory))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }
}
