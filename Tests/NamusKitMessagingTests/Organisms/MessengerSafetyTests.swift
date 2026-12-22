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
    let alice = Identity()
    let mallory = Identity()
    let now = TestNow(at(1_000))

    func makeBob(
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) async throws -> Person {
        try await Person.make(isSending: true, now: now, senderPolicy: senderPolicy)
    }

    /// Makes Bob a member of a group with Alice and Mallory in it.
    func joinTeam(_ bob: Person) {
        bob.join("team", with: [alice.publicIdentity, mallory.publicIdentity])
    }

    func sealed(_ event: Event, from sender: Identity? = nil, to bob: Person) throws -> Data {
        try event.sealed(from: sender ?? alice, to: bob.publicIdentity)
    }

    /// The next receipt Bob sends, opened by `recipient`.
    func nextReceipt(
        _ sent: inout AsyncStream<Outbox.Item>.Iterator,
        openedBy recipient: Identity? = nil
    ) async throws -> Event.Content {
        let item = try await sent.expectNext()
        return try Event.open(item.payload, by: recipient ?? alice).event.content
    }

    // MARK: Message IDs

    @Test func anIDAnotherSenderUsedFirstDoesNotHideTheRealMessage() async throws {
        let bob = try await makeBob()
        joinTeam(bob)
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
        joinTeam(bob)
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
        let key = id.key(in: .direct(alice.fingerprint), by: alice.fingerprint)
        #expect(try await bob.store.loadMessage(key)?.body.text == "Edited")
        // The message's receipt, and the edit's.
        #expect(await bob.messenger.receiptItems.count == 2)
    }

    @Test func aChangeToAMessageRemovedHereIsAnsweredAndNotHeld() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now)
        joinTeam(bob)
        let id = Message.ID()
        let message = Event.message("Delete me here", id: id.rawValue, group: "team", date: at(10))
        try await bob.messenger.receive(sealed(message, to: bob))
        try await bob.messenger.removeMessage(id.key(in: .group("team"), by: alice.fingerprint))

        // Alice edits her message, and Mallory reacts to it: neither can apply here, as the message never comes again.
        let edit = Event.change(.edit(id, text: "Edited"), group: "team", date: at(20))
        let reaction = Event.change(.reaction(id, emoji: "👍"), group: "team", date: at(30))
        #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .unchanged)
        #expect(try await bob.messenger.receive(sealed(reaction, from: mallory, to: bob)) == .unchanged)

        #expect(await bob.messenger.heldEvents.count == 0)
        // The message's receipt, the edit's and the reaction's.
        #expect(await bob.messenger.receiptItems.count == 3)
    }

    @Test func aChangeToAMessageRetentionRemovedIsAnsweredWhileOneToAMessageNotYetHereWaits() async throws {
        let bob = try await Person.make(now: now)
        let message = Event.message("Old news", date: at(100))
        try await bob.messenger.receive(sealed(message, to: bob))
        now.advance(by: 60)
        try await bob.messenger.removeMessages(before: now.now)

        // Retention removed the message, so it never comes again: the edit is answered and dropped.
        let edit = Event.change(.edit(Message.ID(message.id), text: "Edited"), date: at(200))
        #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .unchanged)
        // A message sent as long ago may still arrive, late, and be kept: a reaction to it waits.
        let reaction = Event.change(.reaction(Message.ID(), emoji: "👍"), date: at(100))
        #expect(try await bob.messenger.receive(sealed(reaction, to: bob)) == .deferred)

        #expect(await bob.messenger.heldEvents.count == 1)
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
        let key = id.key(in: .direct(alice.fingerprint), by: alice.fingerprint)
        #expect(try await bob.store.loadMessage(key)?.reactions.isEmpty == true)
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: "❤️"), date: at(50)), to: bob))
        #expect(try await bob.store.loadMessage(key)?.reactions.map(\.emoji) == ["❤️"])
    }

    @Test func aTakeBackHeldWithItsReactionWinsWhateverTheOrder() async throws {
        let bob = try await makeBob()
        let id = Message.ID()
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: nil), date: at(40)), to: bob))
        try await bob.messenger.receive(sealed(.change(.reaction(id, emoji: "👍"), date: at(30)), to: bob))

        try await bob.messenger.receive(sealed(.message("Lunch?", id: id.rawValue, date: at(10)), to: bob))

        let key = id.key(in: .direct(alice.fingerprint), by: alice.fingerprint)
        #expect(try await bob.store.loadMessage(key)?.reactions.isEmpty == true)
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
        bob.join("team", with: [alice.publicIdentity])
        let event = Event.message("Hi team", group: "team")

        try await bob.messenger.receive(sealed(event, to: bob))

        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
        #expect(try await bob.store.loadConversation(.group("team"))?.isRequest == false)
        await #expect(throws: MessagingError.invalidConversation) {
            var group = Conversation(group: "other")
            group.isRequest = true
            try await bob.store.save(group)
        }
    }

    // MARK: Events that can't apply

    @Test func anEditFromSomeoneElseIsAnsweredSoItIsNotSentAgain() async throws {
        let bob = try await makeBob()
        joinTeam(bob)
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

    @Test func aGroupMessageThatComesBeforeItsGroupIsTakenInOnceTheGroupAdmitsItsSender() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event.message("Welcome", group: "team")
        #expect(try await bob.messenger.receive(sealed(event, to: bob)) == .deferred)
        var updates = await bob.store.updates(in: .group("team")).makeAsyncIterator()

        bob.join("team", with: [alice.publicIdentity])

        #expect(try await updates.expectNext() == .conversationSaved(Conversation(group: "team")))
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

        let read = try await bob.messenger.markRead(through: Message.ID(first.id).key(in: chat, by: alice.fingerprint))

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
        try await bob.messenger.markRead(through: Message.ID(first.id).key(in: chat, by: alice.fingerprint))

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
        try await bob.messenger.markRead(through: Message.ID(first.id).key(in: chat, by: alice.fingerprint))

        try await bob.messenger.acceptRequest(chat)

        // The delivery receipt alone.
        #expect(await bob.messenger.receiptItems.count == 1)
    }
}
