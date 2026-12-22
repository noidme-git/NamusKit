import Foundation
import NamusKitIdentity
import NamusKitSync
import Synchronization
import Testing
@testable import NamusKitMessaging

/// What a sender can't do to a receiving messenger: take another author's message ID, fill its memory, bring back a
/// reaction or a message that was removed, or reach a person whose app refuses them.
@Suite(.timeLimit(.minutes(1)))
struct MessengerSafetyTests {
    private let alice = Identity()
    private let mallory = Identity()
    private let now = TestNow(at(1_000))

    private func makeBob(
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) async throws -> Person {
        try await Person.make(isSending: true, now: now, senderPolicy: senderPolicy)
    }

    /// A group with Alice and Mallory in it.
    private var team: Conversation {
        Conversation(group: "team", participants: [alice.publicIdentity, mallory.publicIdentity])
    }

    private func sealed(_ event: Event, from sender: Identity? = nil, to bob: Person) throws -> Data {
        try event.sealed(from: sender ?? alice, to: bob.publicIdentity)
    }

    /// The next receipt Bob sends, opened by `recipient`.
    private func nextReceipt(
        _ sent: inout AsyncStream<Outbox.Item>.Iterator,
        openedBy recipient: Identity? = nil
    ) async throws -> Event.Content {
        let item = try await sent.expectNext()
        return try Event.open(item.payload, by: recipient ?? alice).event.content
    }

    // MARK: Message IDs

    @Test func anIDAnotherSenderUsedFirstDoesNotHideTheRealMessage() async throws {
        let bob = try await makeBob()
        try await bob.store.save(team)
        var sent = bob.sent.makeAsyncIterator()
        let id = Message.ID()

        // Mallory saw Alice's ID in the group and gets a direct message with it to Bob first.
        try await bob.messenger.receive(sealed(.message("Decoy", id: id.rawValue), from: mallory, to: bob))
        _ = try await nextReceipt(&sent, openedBy: mallory)
        let real = try await bob.messenger.receive(sealed(.message("Real", id: id.rawValue, group: "team"), to: bob))

        guard case .message(let message) = real else {
            Issue.record("Expected Alice's message, got \(real)")
            return
        }
        #expect(message.author == alice.fingerprint)
        #expect(try await bob.store.loadMessages(in: .group("team"), limit: 10).map(\.body.text) == ["Real"])
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [id.rawValue]))
    }

    @Test func anEditReachesOnlyItsAuthorsMessageWhenAnIDIsReused() async throws {
        let bob = try await makeBob()
        try await bob.store.save(team)
        let id = Message.ID()
        let decoy = Event.message("Decoy", id: id.rawValue, group: "team")
        try await bob.messenger.receive(sealed(decoy, from: mallory, to: bob))
        try await bob.messenger.receive(sealed(.message("Real", id: id.rawValue, group: "team"), to: bob))

        let edit = Event.change(.edit(id, text: "Edited"), group: "team", date: at(500))
        try await bob.messenger.receive(sealed(edit, to: bob))

        let texts = try await bob.store.loadMessages(in: .group("team"), limit: 10).map(\.body.text)
        #expect(texts == ["Decoy", "Edited"])
    }

    // MARK: Held changes

    @Test func changesHeldForAMissingMessageAreMergedPerSenderAndKind() async throws {
        let bob = try await makeBob()
        let missing = Message.ID()

        for second in 1...50 {
            let edit = Event.change(.edit(missing, text: "Edit \(second)"), date: at(TimeInterval(second)))
            #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .deferred)
            let reaction = Event.change(.reaction(missing, emoji: "👍"), date: at(TimeInterval(second)))
            try await bob.messenger.receive(sealed(reaction, to: bob))
        }

        #expect(await bob.messenger.heldEvents.count == 2)
        let arrival = try await bob.messenger.receive(sealed(.message("Original", id: missing.rawValue), to: bob))
        guard case .message(let message) = arrival else {
            Issue.record("Expected a message")
            return
        }
        #expect(message.body.text == "Edit 50")
        #expect(message.reactions == [Reaction(author: alice.fingerprint, emoji: "👍", date: at(50))])
        #expect(await bob.messenger.heldEvents.count == 0)
    }

    @Test func aChangeHeldForAMissingMessageWaitsUnansweredUntilItApplies() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now)
        let id = Message.ID()
        let edit = Event.change(.edit(id, text: "Edited"), date: at(20))

        #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .deferred)

        // Held in memory alone: answered now, it would be lost for good on a relaunch.
        #expect(await bob.messenger.receiptItems.isEmpty)
        try await bob.messenger.receive(sealed(.message("Original", id: id.rawValue, date: at(10)), to: bob))
        #expect(try await bob.store.loadMessage(id)?.body.text == "Edited")
        // The message's receipt, and the edit's.
        #expect(await bob.messenger.receiptItems.count == 2)
    }

    @Test func aHeldChangeIsAnsweredOnceItsMessageComes() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let id = Message.ID()
        let reaction = Event.change(.reaction(id, emoji: "👍"), date: at(20))
        let message = Event.message("Lunch?", id: id.rawValue, date: at(10))
        try await bob.messenger.receive(sealed(reaction, to: bob))

        try await bob.messenger.receive(sealed(message, to: bob))

        let answered = [try await nextReceipt(&sent), try await nextReceipt(&sent)]
        #expect(answered.contains(.receipt(.delivered, ids: [reaction.id])))
        #expect(answered.contains(.receipt(.delivered, ids: [message.id])))
    }

    @Test func heldEventsAreCappedByCountAndSizeOldestFirst() {
        var held = HeldEvents(maximumCount: 3, maximumByteCount: 1_000)
        let sender = alice.publicIdentity
        let chat = Conversation.ID.direct(alice.fingerprint)
        let targets = (0..<5).map { _ in Message.ID() }
        for target in targets {
            let deletion = Event.change(.deletion(target))
            held.hold(deletion, from: sender, byteCount: 10, decision: .accept, until: .message(chat, target))
        }
        #expect(held.count == 3)
        #expect(held.take(.message(chat, targets[0])).isEmpty)
        #expect(held.take(.message(chat, targets[4])).count == 1)

        held.hold(.message("Big"), from: sender, byteCount: 995, decision: .accept, until: .group("team"))
        #expect(held.byteCount <= 1_000)
        #expect(held.count == 1)
    }

    // MARK: Reactions

    @Test func aReactionOlderThanItsTakeBackStaysOut() async throws {
        let bob = try await makeBob()
        let id = Message.ID()
        try await bob.messenger.receive(sealed(.message("Lunch?", id: id.rawValue, date: at(10)), to: bob))

        // The take-back, sent later, comes first.
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: nil), date: at(40)), to: bob))
        let late = try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: "👍"), date: at(30)), to: bob))

        #expect(late == .unchanged)
        #expect(try await bob.store.loadMessage(id)?.reactions.isEmpty == true)
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: "❤️"), date: at(50)), to: bob))
        #expect(try await bob.store.loadMessage(id)?.reactions.map(\.emoji) == ["❤️"])
    }

    @Test func aTakeBackHeldWithItsReactionWinsWhateverTheOrder() async throws {
        let bob = try await makeBob()
        let id = Message.ID()
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: nil), date: at(40)), to: bob))
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: "👍"), date: at(30)), to: bob))

        try await bob.messenger.receive(sealed(.message("Lunch?", id: id.rawValue, date: at(10)), to: bob))

        #expect(try await bob.store.loadMessage(id)?.reactions.isEmpty == true)
    }

    // MARK: Removed messages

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
        try await bob.messenger.removeMessage(Message.ID(event.id))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).isEmpty)
    }

    @Test func aMessageOlderThanTheRetentionCutoffStaysOut() async throws {
        let bob = try await makeBob()
        let old = Event.message("Last month", date: at(10))
        try await bob.messenger.receive(sealed(old, to: bob))
        try await bob.messenger.removeMessages(sentBefore: at(500))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(old, to: bob)) == .duplicate)
        let new = try await fresh.receive(sealed(.message("Today", date: at(600)), to: bob))
        let history = try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10)
        #expect(history.map(\.body.text) == ["Today"])
        guard case .message = new else {
            Issue.record("Expected a message")
            return
        }
    }

    @Test func removalsAreForgottenOnceCopiesCanNoLongerArrive() async throws {
        let bob = try await makeBob()
        let event = Event.message("Gone", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeMessage(Message.ID(event.id))
        now.advance(by: MessageStore.removalMemory + 1)

        // Another removal makes the store forget the old one.
        let other = Event.message("Also gone", date: now.now)
        try await bob.messenger.receive(sealed(other, to: bob))
        try await bob.messenger.removeMessage(Message.ID(other.id))

        #expect(try await bob.store.rememberedRemovalCount() == 1)
    }

    @Test func aRemovedMessageReplayedOnceItsRemovalIsForgottenStaysOut() async throws {
        let bob = try await makeBob()
        let event = Event.message("Delete me here", date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        try await bob.messenger.removeMessage(Message.ID(event.id))
        now.advance(by: MessageStore.removalMemory + 1)
        let other = Event.message("Also gone", date: now.now)
        try await bob.messenger.receive(sealed(other, to: bob))
        try await bob.messenger.removeMessage(Message.ID(other.id))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        // A stored copy of the sealed data, sent again: older than any removal the store remembers.
        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).isEmpty)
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
        try await bob.messenger.removeMessage(Message.ID(other.id))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox, now: now.closure)

        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }

    // MARK: Sender policy

    @Test func aRefusedSenderGetsNoConversationAndNoReceipt() async throws {
        let refused = mallory.fingerprint
        let bob = try await makeBob { $0.fingerprint == refused ? .refuse : .accept }

        let arrival = try await bob.messenger.receive(sealed(.message("Spam"), from: mallory, to: bob))

        #expect(arrival == .refused)
        #expect(try await bob.store.loadSummaries().isEmpty)
        #expect(await bob.messenger.receiptItems.isEmpty)
    }

    @Test func aStrangerHeldAsARequestIsAnsweredOnlyOnceAccepted() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        let first = Event.message("Hi, we met yesterday", date: at(10))

        try await bob.messenger.receive(sealed(first, to: bob))
        try await bob.messenger.receive(sealed(first, to: bob))

        let chat = Conversation.ID.direct(alice.fingerprint)
        #expect(try await bob.store.loadConversation(chat)?.isRequest == true)
        #expect(await bob.messenger.receiptItems.isEmpty)

        try await bob.messenger.acceptRequest(chat)

        #expect(try await bob.store.loadConversation(chat)?.isRequest == false)
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [first.id]))
        let second = Event.message("Great", date: at(20))
        try await bob.messenger.receive(sealed(second, to: bob))
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [second.id]))
    }

    @Test func aGroupIsNeverARequest() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        try await bob.store.save(Conversation(group: "team", participants: [alice.publicIdentity]))
        let event = Event.message("Hi team", group: "team")

        try await bob.messenger.receive(sealed(event, to: bob))

        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
        await #expect(throws: MessagingError.invalidConversation) {
            var group = Conversation(group: "other", participants: [])
            group.isRequest = true
            try await bob.store.save(group)
        }
    }

    // MARK: Events that can't apply

    @Test func anEditFromSomeoneElseIsAnsweredSoItIsNotSentAgain() async throws {
        let bob = try await makeBob()
        try await bob.store.save(team)
        var sent = bob.sent.makeAsyncIterator()
        let id = Message.ID()
        try await bob.messenger.receive(sealed(.message("Mine", id: id.rawValue, group: "team"), to: bob))
        _ = try await nextReceipt(&sent)
        let edit = Event.change(.edit(id, text: "Not yours"), group: "team")

        await #expect(throws: MessagingError.notEditable) {
            try await bob.messenger.receive(sealed(edit, from: mallory, to: bob))
        }

        #expect(try await nextReceipt(&sent, openedBy: mallory) == .receipt(.delivered, ids: [edit.id]))
    }

    @Test func aGroupMessageThatComesBeforeItsGroupIsTakenInOnceTheGroupIsSaved() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event.message("Welcome", group: "team")
        #expect(try await bob.messenger.receive(sealed(event, to: bob)) == .deferred)
        var updates = await bob.store.updates(in: .group("team")).makeAsyncIterator()

        try await bob.store.save(Conversation(group: "team", participants: [alice.publicIdentity]))

        let group = Conversation(group: "team", participants: [alice.publicIdentity])
        #expect(try await updates.expectNext() == .conversationSaved(group))
        guard case .messagesSaved(let messages, _) = try await updates.expectNext() else {
            Issue.record("Expected the held message")
            return
        }
        #expect(messages.map(\.body.text) == ["Welcome"])
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
    }
}

// MARK: Read receipts for requests

extension MessengerSafetyTests {
    @Test func readingARequestSendsTheStrangerNoReadReceipt() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now) { _ in .holdAsRequest }
        let first = Event.message("Hi, we met yesterday", date: at(10))
        try await bob.messenger.receive(sealed(first, to: bob))
        let chat = Conversation.ID.direct(alice.fingerprint)

        let read = try await bob.messenger.markRead(in: chat, through: Message.ID(first.id))

        #expect(read.map(\.id.rawValue) == [first.id])
        #expect(await bob.messenger.receiptItems.isEmpty)
        try await bob.messenger.acceptRequest(chat)
        // A delivery receipt and the read receipt held back.
        #expect(await bob.messenger.receiptItems.count == 2)
    }

    @Test func acceptingARequestSendsTheReadReceiptsHeldBack() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        let first = Event.message("Hi, we met yesterday", date: at(10))
        let second = Event.message("Are you there?", date: at(20))
        try await bob.messenger.receive(sealed(first, to: bob))
        try await bob.messenger.receive(sealed(second, to: bob))
        let chat = Conversation.ID.direct(alice.fingerprint)
        try await bob.messenger.markRead(in: chat, through: Message.ID(first.id))

        try await bob.messenger.acceptRequest(chat)

        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [first.id, second.id]))
        #expect(try await nextReceipt(&sent) == .receipt(.read, ids: [first.id]))
    }

    @Test func acceptingARequestSendsNoReadReceiptWhileTheyAreOff() async throws {
        let bob = try await Person.make(
            receiptPolicy: ReceiptPolicy(sendsReadReceipts: false), now: now
        ) { _ in .holdAsRequest }
        let first = Event.message("Hi, we met yesterday", date: at(10))
        try await bob.messenger.receive(sealed(first, to: bob))
        let chat = Conversation.ID.direct(alice.fingerprint)
        try await bob.messenger.markRead(in: chat, through: Message.ID(first.id))

        try await bob.messenger.acceptRequest(chat)

        // The delivery receipt alone.
        #expect(await bob.messenger.receiptItems.count == 1)
    }
}
