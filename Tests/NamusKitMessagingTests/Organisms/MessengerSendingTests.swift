import Foundation
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Sending, with outboxes that never start: items stay queued, and the tests hand the messenger the outbox's updates.
@Suite(.timeLimit(.minutes(1)))
struct MessengerSendingTests {
    @Test func aMessageIsStoredQueuedForEachMember() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let ben = Identity().publicIdentity
        alice.join("team", with: [ana, ben])

        let message = try await alice.messenger.send(Message.Body(text: "Hi all"), in: .group("team"))

        #expect(message.direction == .outgoing)
        #expect(message.author == alice.fingerprint)
        #expect(message.deliveryStates == [ana.fingerprint: .queued, ben.fingerprint: .queued])
        #expect(try await alice.store.loadMessage(message.key) == message)
        for participant in [ana, ben] {
            #expect(await alice.outbox.state(of: message.id.rawValue, to: participant.destination) == .queued)
        }
    }

    @Test func eachParticipantGetsTheMessageSealedToThem() async throws {
        let alice = try await Person.make(isSending: true)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()

        let message = try await alice.messenger.send(
            Message.Body(text: "Hello", attachments: [Message.Attachment(reference: "r", contentType: "image/jpeg")]),
            in: chat.id,
            inReplyTo: Message.ID("earlier")
        )

        let item = try await sent.expectNext()
        #expect(item.id == message.id.rawValue)
        #expect(item.destination == bob.fingerprint.hexEncodedString())
        #expect(item.priority == .high)
        let (event, sender) = try open(item, by: bob)
        #expect(sender == alice.publicIdentity)
        #expect(event == Event(message: message))
        #expect(event.group == nil)
    }

    @Test func aGroupMessageNamesItsGroup() async throws {
        let alice = try await Person.make(isSending: true)
        let bob = try await Person.make()
        alice.join("team", with: [bob.publicIdentity])
        var sent = alice.sent.makeAsyncIterator()

        try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))

        #expect(try open(try await sent.expectNext(), by: bob).event.group == "team")
    }

    @Test func nothingToSendIsRefused() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let chat = try await alice.messenger.conversation(with: Identity().publicIdentity)

        await #expect(throws: MessagingError.emptyMessage) {
            try await alice.messenger.send(Message.Body(text: "  "), in: chat.id)
        }
        await #expect(throws: MessagingError.conversationNotFound) {
            try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("missing"))
        }
        await #expect(throws: MessagingError.tooLarge) {
            try await alice.messenger.send(Message.Body(text: String(repeating: "a", count: 2 << 20)), in: chat.id)
        }
        #expect(try await alice.store.loadMessages(in: chat.id, limit: 10).isEmpty)
    }

    @Test func theConversationWithAPersonIsMadeOnceAndKept() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        var chat = try await alice.messenger.conversation(with: ana)
        chat.title = "Ana"
        try await alice.store.save(chat)

        #expect(try await alice.messenger.conversation(with: ana) == chat)
    }

    // MARK: Delivery states

    @Test func outboxUpdatesMoveEachParticipantOn() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: chat.id)
        let destination = ana.fingerprint.hexEncodedString()

        for state in [DeliveryState.sending, .accepted, .delivered] {
            await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: destination, state: state))
            #expect(try await alice.store.loadMessage(message.key)?.deliveryState == state)
        }
    }

    @Test func aLateUpdateNeverTakesADeliveredMessageBack() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: chat.id)
        let destination = ana.fingerprint.hexEncodedString()

        await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: destination, state: .read))
        await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: destination, state: .accepted))
        await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: destination, state: .delivered))

        #expect(try await alice.store.loadMessage(message.key)?.deliveryState == .read)
    }

    @Test func anUpdateForSomeoneTheMessageDidNotGoToChangesNothing() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let chat = try await alice.messenger.conversation(with: Identity().publicIdentity)
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: chat.id)
        let stranger = Identity().fingerprint.hexEncodedString()

        await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: stranger, state: .read))
        await alice.messenger.apply(Outbox.Update(id: message.id.rawValue, destination: "not hex", state: .read))

        #expect(try await alice.store.loadMessage(message.key)?.deliveryState == .queued)
    }

    @Test func aFailedMessageIsSentAgainToThoseItFailedToReach() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let ben = Identity().publicIdentity
        alice.join("team", with: [ana, ben])
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))
        let anaDestination = ana.fingerprint.hexEncodedString()
        let benDestination = ben.fingerprint.hexEncodedString()
        await alice.outbox.cancel(message.id.rawValue, to: anaDestination)
        await alice.messenger.apply(.failed(.expired), to: message.id, for: anaDestination)
        await alice.messenger.apply(.delivered, to: message.id, for: benDestination)

        try await alice.messenger.resend(message.key)

        let stored = try await alice.store.loadMessage(message.key)
        #expect(stored?.deliveryStates == [ana.fingerprint: .queued, ben.fingerprint: .delivered])
        #expect(await alice.outbox.state(of: message.id.rawValue, to: anaDestination) == .queued)
    }

    @Test func onlyOwnMessagesCanBeSentAgainEditedOrDeleted() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let theirs = storedMessage("Theirs", in: chat.id, author: ana.fingerprint)
        try await alice.store.add(theirs)

        await #expect(throws: MessagingError.notEditable) { try await alice.messenger.resend(theirs.key) }
        await #expect(throws: MessagingError.notEditable) { try await alice.messenger.edit(theirs.key, text: "x") }
        await #expect(throws: MessagingError.notEditable) { try await alice.messenger.delete(theirs.key) }
        await #expect(throws: MessagingError.messageNotFound) {
            try await alice.messenger.delete(Message.ID("missing").key(in: chat.id, by: alice.fingerprint))
        }
    }

    @Test func messagesTheLastRunStoredButDidNotQueueAreQueuedAtStart() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = Conversation(with: ana)
        try await alice.store.save(chat)
        let stranded = Message(
            conversationID: chat.id,
            author: alice.fingerprint,
            direction: .outgoing,
            sentDate: startDate,
            body: Message.Body(text: "Stranded"),
            deliveryStates: [ana.fingerprint: .queued]
        )
        try await alice.store.add(stranded)

        await alice.messenger.start()

        #expect(await alice.outbox.state(of: stranded.id.rawValue, to: ana.fingerprint.hexEncodedString()) == .queued)
    }

    // MARK: Members taken out

    @Test func deletingForEveryoneTakesOutTheCopyQueuedForSomeoneTakenOutSince() async throws {
        // Not following the groups, so only the deletion itself can take the copy out.
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let cat = Identity().publicIdentity
        alice.join("team", with: [ana, cat])
        let message = try await alice.messenger.send(Message.Body(text: "Not for Cat any more"), in: .group("team"))
        alice.join("team", with: [ana])

        try await alice.messenger.delete(message.key)

        #expect(await alice.outbox.state(of: message.id.rawValue, to: cat.destination) == nil)
        #expect(await alice.outbox.state(of: message.id.rawValue, to: ana.destination) == nil)
    }

    @Test func someoneTakenOutOfAGroupNoLongerHoldsItsMessagesBack() async throws {
        let alice = try await Person.make()
        let ana = Identity().publicIdentity
        let cat = Identity().publicIdentity
        alice.join("team", with: [ana, cat])
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))
        await alice.messenger.apply(.delivered, to: message.id, for: ana.destination)
        var updates = await alice.store.updates(in: .group("team")).makeAsyncIterator()

        alice.join("team", with: [ana])

        guard case .messagesSaved(let saved, _) = try await updates.expectNext() else {
            Issue.record("Expected the message without Cat")
            return
        }
        #expect(saved.map(\.deliveryStates) == [[ana.fingerprint: .delivered]])
        #expect(saved.first?.deliveryState == .delivered)
        #expect(await alice.outbox.state(of: message.id.rawValue, to: cat.destination) == nil)
    }

    @Test func wordOfAChangeThatComesLateLeavesSomeoneAddedSinceTheirCopy() async throws {
        // Not following the groups: the test hands the messenger the word itself, as a stream that fell behind does.
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let cat = Identity().publicIdentity
        alice.join("team", with: [ana])
        alice.join("team", with: [ana, cat])
        let message = try await alice.messenger.send(Message.Body(text: "Welcome"), in: .group("team"))

        await alice.messenger.groupChanged("team")

        #expect(await alice.outbox.state(of: message.id.rawValue, to: cat.destination) == .queued)
        #expect(try await alice.store.loadMessage(message.key)?.deliveryStates[cat.fingerprint] == .queued)
    }

    @Test func aFailureForSomeoneTakenOutWhileTheMessengerWasStoppedClearsAtStart() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let cat = Identity().publicIdentity
        alice.join("team", with: [ana, cat])
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))
        await alice.messenger.apply(.delivered, to: message.id, for: ana.destination)
        await alice.outbox.cancel(message.id.rawValue, to: cat.destination)
        await alice.messenger.apply(.failed(.expired), to: message.id, for: cat.destination)
        alice.join("team", with: [ana])

        await alice.messenger.start()

        let stored = try await alice.store.loadMessage(message.key)
        #expect(stored?.deliveryStates == [ana.fingerprint: .delivered])
        #expect(stored?.deliveryState == .delivered)
    }
}

// MARK: Parts

extension MessengerSendingTests {
    @Test func partNeedsFallbackText() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let chat = try await alice.messenger.conversation(with: Identity().publicIdentity)
        let photo = Message.Attachment(reference: "r", contentType: "image/jpeg")

        // A reader that doesn't know the part shows the text, so there must be some, attachments or not.
        await #expect(throws: MessagingError.emptyMessage) {
            try await alice.messenger.send(Message.Body(text: " ", attachments: [photo], part: .offer(5)), in: chat.id)
        }
        #expect(try await alice.store.loadMessages(in: chat.id, limit: 10).isEmpty)

        let message = try await alice.messenger.send(Message.Body(text: "Offered 500", part: .offer(5)), in: chat.id)

        #expect(try await alice.store.loadMessage(message.key)?.body.part == .offer(5))
        await #expect(throws: MessagingError.emptyMessage) {
            try await alice.messenger.edit(message.key, text: "", part: .offer(4))
        }
    }
}
