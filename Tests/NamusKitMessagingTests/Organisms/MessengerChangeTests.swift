import Foundation
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Edits, deletions, reactions, read receipts and removals sent from this device.
@Suite(.timeLimit(.minutes(1)))
struct MessengerChangeTests {
    // MARK: Changes

    @Test func anEditChangesTheTextHereAndGoesToEveryone() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        var sent = alice.sent.makeAsyncIterator()
        let message = try await alice.messenger.send(Message.Body(text: "Helo"), in: chat.id)
        _ = try await sent.expectNext()
        now.advance(by: 60)

        let edited = try await alice.messenger.edit(message.id, text: "Hello")

        #expect(edited.body.text == "Hello")
        #expect(edited.editDate == at(60))
        let (event, _) = try open(try await sent.expectNext(), by: bob)
        #expect(event.content == .edit(message.id, text: "Hello"))
        await #expect(throws: MessagingError.emptyMessage) { try await alice.messenger.edit(message.id, text: "") }
    }

    @Test func aDeletionGoesToEveryoneAndUnsentCopiesNeverGo() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let ben = Identity().publicIdentity
        try await alice.store.save(Conversation(group: "team", participants: [ana, ben]))
        let message = try await alice.messenger.send(Message.Body(text: "Oops"), in: .group("team"))
        let anaDestination = ana.fingerprint.hexEncodedString()
        let benDestination = ben.fingerprint.hexEncodedString()
        await alice.messenger.apply(.accepted, to: message.id, for: anaDestination)

        let deleted = try await alice.messenger.delete(message.id)

        #expect(deleted.isDeleted)
        #expect(deleted.body.text.isEmpty)
        // Ben was never sent it, and won't be.
        #expect(await alice.outbox.state(of: message.id.rawValue, to: benDestination) == nil)

        await #expect(throws: MessagingError.notEditable) { try await alice.messenger.delete(message.id) }
        await #expect(throws: MessagingError.notEditable) {
            try await alice.messenger.react(to: message.id, with: "👍")
        }
    }

    @Test func aDeletionReachesThoseTheStoreStillShowsAsQueued() async throws {
        // The outbox's transport took both copies, but the messenger hasn't heard: the store still says queued.
        let alice = try await Person.make(isSending: true, followsOutbox: false)
        let ana = try await Person.make()
        let ben = try await Person.make()
        try await alice.store.save(Conversation(group: "team", participants: [ana.publicIdentity, ben.publicIdentity]))
        var sent = alice.sent.makeAsyncIterator()
        let message = try await alice.messenger.send(Message.Body(text: "Oops"), in: .group("team"))
        _ = try [await sent.expectNext(), await sent.expectNext()]
        #expect(try await alice.store.loadMessage(message.id)?.deliveryStates[ana.fingerprint] == .queued)

        try await alice.messenger.delete(message.id)

        var deletions: [Fingerprint: Event.Content] = [:]
        for _ in 0..<2 {
            let item = try await sent.expectNext()
            let recipient = item.destination == ana.publicIdentity.destination ? ana : ben
            deletions[recipient.fingerprint] = try open(item, by: recipient).event.content
        }
        #expect(deletions == [ana.fingerprint: .deletion(message.id), ben.fingerprint: .deletion(message.id)])
    }

    @Test func aReactionReplacesTheLastAndCanBeTakenBack() async throws {
        let now = TestNow()
        let alice = try await Person.make(isSending: true, now: now)
        let bob = try await Person.make()
        let chat = try await alice.messenger.conversation(with: bob.publicIdentity)
        let theirs = storedMessage("Lunch?", in: chat.id, author: bob.fingerprint)
        try await alice.store.add(theirs)
        var sent = alice.sent.makeAsyncIterator()

        _ = try await alice.messenger.react(to: theirs.id, with: "👍")
        now.advance(by: 1)
        let replaced = try await alice.messenger.react(to: theirs.id, with: "😂")
        #expect(replaced.reactions == [Reaction(author: alice.fingerprint, emoji: "😂", date: at(1))])
        now.advance(by: 1)
        let removed = try await alice.messenger.react(to: theirs.id, with: nil)
        #expect(removed.reactions.isEmpty)

        let events = try [await sent.expectNext(), await sent.expectNext(), await sent.expectNext()].map {
            try open($0, by: bob).event.content
        }
        #expect(events == [
            .reaction(theirs.id, emoji: "👍"), .reaction(theirs.id, emoji: "😂"), .reaction(theirs.id, emoji: nil)
        ])
        await #expect(throws: MessagingError.invalidReaction) {
            try await alice.messenger.react(to: theirs.id, with: "")
        }
        await #expect(throws: MessagingError.invalidReaction) {
            try await alice.messenger.react(to: theirs.id, with: String(repeating: "x", count: 65))
        }
    }

    // MARK: Concurrency

    @Test func anEditRacingADeletionNeverBringsTheTextBack() async throws {
        for _ in 0..<20 {
            let alice = try await Person.make(followsOutbox: false)
            let chat = try await alice.messenger.conversation(with: Identity().publicIdentity)
            let message = try await alice.messenger.send(Message.Body(text: "Secret"), in: chat.id)

            async let edited: Message? = try? alice.messenger.edit(message.id, text: "Still secret")
            async let deleted: Message? = try? alice.messenger.delete(message.id)
            _ = await (edited, deleted)

            let stored = try #require(try await alice.store.loadMessage(message.id))
            #expect(stored.isDeleted)
            #expect(stored.body.text.isEmpty)
        }
    }

    @Test func startingTwiceAtOnceFollowsOnce() async throws {
        let alice = try await Person.make(followsOutbox: false)

        async let first: Void = alice.messenger.start()
        async let second: Void = alice.messenger.start()
        _ = await (first, second)

        #expect(await alice.messenger.followTasks.count == 2)
        await alice.messenger.stop()
        #expect(await alice.messenger.followTasks.isEmpty)
    }

    // MARK: Read receipts

    @Test func markingReadSendsReadReceiptsToEachAuthor() async throws {
        let alice = try await Person.make(isSending: true)
        let ana = try await Person.make()
        let ben = try await Person.make()
        try await alice.store.save(Conversation(group: "team", participants: [ana.publicIdentity, ben.publicIdentity]))
        let fromAna = storedMessage("a", id: "a", in: .group("team"), author: ana.fingerprint, sentAt: 1)
        let fromBen = storedMessage("b", id: "b", in: .group("team"), author: ben.fingerprint, sentAt: 2)
        try await alice.store.add(fromAna)
        try await alice.store.add(fromBen)
        var sent = alice.sent.makeAsyncIterator()

        let read = try await alice.messenger.markRead(in: .group("team"), through: fromBen.id)

        #expect(read.map(\.id) == [fromAna.id, fromBen.id])
        var receipts: [Fingerprint: Event.Content] = [:]
        for _ in 0..<2 {
            let item = try await sent.expectNext()
            #expect(item.priority == .low)
            let recipient = item.destination == ana.fingerprint.hexEncodedString() ? ana : ben
            receipts[recipient.fingerprint] = try open(item, by: recipient).event.content
        }
        #expect(receipts == [
            ana.fingerprint: .receipt(.read, ids: ["a"]),
            ben.fingerprint: .receipt(.read, ids: ["b"])
        ])
    }

    @Test func noReadReceiptGoesWhileTheyAreOff() async throws {
        let alice = try await Person.make(receiptPolicy: ReceiptPolicy(sendsReadReceipts: false))
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = storedMessage("a", in: chat.id, author: ana.fingerprint)
        try await alice.store.add(message)

        try await alice.messenger.markRead(in: chat.id, through: message.id)

        #expect(try await alice.store.unreadCount(in: chat.id) == 0)
        #expect(await alice.messenger.receiptItems.isEmpty)
    }

    @Test func aReceiptLeavesTheOutboxOnceATransportTakesIt() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = storedMessage("a", in: chat.id, author: ana.fingerprint)
        try await alice.store.add(message)
        try await alice.messenger.markRead(in: chat.id, through: message.id)
        let receipt = try #require(await alice.messenger.receiptItems.first)
        #expect(await alice.outbox.state(of: receipt.id, to: receipt.destination) == .queued)

        await alice.messenger.apply(Outbox.Update(id: receipt.id, destination: receipt.destination, state: .accepted))

        #expect(await alice.outbox.state(of: receipt.id, to: receipt.destination) == nil)
        #expect(await alice.messenger.receiptItems.isEmpty)
    }

    // MARK: Removing

    @Test func removingAConversationTakesItsItemsOutOfTheOutbox() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: chat.id)

        try await alice.messenger.removeConversation(chat.id)

        #expect(await alice.outbox.state(of: message.id.rawValue, to: ana.fingerprint.hexEncodedString()) == nil)
        #expect(try await alice.store.loadConversation(chat.id) == nil)
    }

    @Test func removingAGroupTakesItsUndeliveredMessagesOutOfTheOutbox() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        try await alice.store.save(Conversation(group: "team", participants: [ana]))
        let message = try await alice.messenger.send(Message.Body(text: "Hi"), in: .group("team"))

        try await alice.messenger.removeConversation(.group("team"))

        #expect(await alice.outbox.state(of: message.id.rawValue, to: ana.fingerprint.hexEncodedString()) == nil)
    }

    @Test func removingAMessageHereTakesItOutOfTheOutbox() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let message = try await alice.messenger.send(Message.Body(text: "Never mind"), in: chat.id)

        try await alice.messenger.removeMessage(message.id)

        #expect(await alice.outbox.state(of: message.id.rawValue, to: ana.destination) == nil)
        #expect(try await alice.store.loadMessage(message.id) == nil)
    }

    @Test func retentionThroughTheMessengerTakesOldUnsentMessagesOutOfTheOutbox() async throws {
        let now = TestNow()
        let alice = try await Person.make(followsOutbox: false, now: now)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        let old = try await alice.messenger.send(Message.Body(text: "Old"), in: chat.id)
        now.advance(by: 100)
        let recent = try await alice.messenger.send(Message.Body(text: "Recent"), in: chat.id)

        #expect(try await alice.messenger.removeMessages(sentBefore: at(50)) == 1)

        #expect(await alice.outbox.state(of: old.id.rawValue, to: ana.destination) == nil)
        #expect(await alice.outbox.state(of: recent.id.rawValue, to: ana.destination) == .queued)
    }

    @Test func removingTheChatWithAPersonLeavesTheirGroupMessagesQueued() async throws {
        let alice = try await Person.make(followsOutbox: false)
        let ana = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: ana)
        try await alice.store.save(Conversation(group: "team", participants: [ana]))
        let groupMessage = try await alice.messenger.send(Message.Body(text: "Hi team"), in: .group("team"))

        try await alice.messenger.removeConversation(chat.id)

        #expect(await alice.outbox.state(of: groupMessage.id.rawValue, to: ana.destination) == .queued)
    }
}
