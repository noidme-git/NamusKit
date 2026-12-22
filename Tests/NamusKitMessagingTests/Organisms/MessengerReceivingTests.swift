import Foundation
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Receiving: Alice is a bare identity that seals events by hand; Bob is the messenger under test, whose outbox sends
/// his receipts through a transport the test reads.
@Suite(.timeLimit(.minutes(1)))
struct MessengerReceivingTests {
    private let alice = Identity()
    private let now = TestNow(at(1_000))

    private func makeBob(receiptPolicy: ReceiptPolicy = ReceiptPolicy()) async throws -> Person {
        try await Person.make(isSending: true, receiptPolicy: receiptPolicy, now: now)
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

    // MARK: Messages

    @Test func aFirstMessageStartsTheConversationWithItsSender() async throws {
        let bob = try await makeBob()
        let event = Event.message("Hi Bob", date: at(990))

        let received = try await bob.messenger.receive(sealed(event, to: bob))

        let chatID = Conversation.ID.direct(alice.fingerprint)
        guard case .message(let message) = received else {
            Issue.record("Expected a message, got \(received)")
            return
        }
        #expect(message.id.rawValue == event.id)
        #expect(message.conversationID == chatID)
        #expect(message.author == alice.fingerprint)
        #expect(message.direction == .incoming)
        #expect(message.sentDate == at(990))
        #expect(!message.isRead)
        #expect(try await bob.store.loadConversation(chatID)?.person == alice.publicIdentity)
        #expect(try await bob.store.unreadCount(in: chatID) == 1)
    }

    @Test func everyMessageFromAPersonLandsInTheirOneConversation() async throws {
        let bob = try await makeBob()

        // As if one came by a nearby link and the other through a server: two sealings, one sender.
        try await bob.messenger.receive(sealed(.message("one", date: at(1)), to: bob))
        try await bob.messenger.receive(sealed(.message("two", date: at(2)), to: bob))

        let summaries = try await bob.store.loadSummaries()
        #expect(summaries.count == 1)
        let history = try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10)
        #expect(history.map(\.body.text) == ["one", "two"])
    }

    @Test func aMessageIsAnsweredWithADeliveryReceipt() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event.message("Hi")

        try await bob.messenger.receive(sealed(event, to: bob))

        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
    }

    @Test func aCopyIsDroppedButAnsweredAgain() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event.message("Hi")

        try await bob.messenger.receive(sealed(event, to: bob))
        let again = try await bob.messenger.receive(sealed(event, to: bob))

        #expect(again == .duplicate)
        #expect(try await bob.store.loadMessages(in: .direct(alice.fingerprint), limit: 10).count == 1)
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [event.id]))
    }

    @Test func aCopyIsDroppedAfterTheMessengerForgetsWhatItSaw() async throws {
        let bob = try await makeBob()
        let event = Event.message("Hi")
        try await bob.messenger.receive(sealed(event, to: bob))
        let fresh = Messenger(identity: bob.identity, store: bob.store, outbox: bob.outbox)

        #expect(try await fresh.receive(sealed(event, to: bob)) == .duplicate)
    }

    @Test func aSenderClockAheadOfOursIsCappedAtArrival() async throws {
        let bob = try await makeBob()

        let received = try await bob.messenger.receive(sealed(.message("From the future", date: at(5_000)), to: bob))

        guard case .message(let message) = received else {
            Issue.record("Expected a message")
            return
        }
        #expect(message.sentDate == now.now)
    }

    @Test func dataThatDoesNotOpenIsRefused() async throws {
        let bob = try await makeBob()
        let forSomeoneElse = try Event.message("Hi").sealed(from: alice, to: Identity().publicIdentity)

        await #expect(throws: IdentityError.self) { try await bob.messenger.receive(Data([1, 2, 3])) }
        await #expect(throws: IdentityError.self) { try await bob.messenger.receive(forSomeoneElse) }
        let garbage = try alice.seal(Data([1, 9, 9]), to: bob.publicIdentity, authenticating: Event.associatedData)
        await #expect(throws: MessagingError.malformedPayload) { try await bob.messenger.receive(garbage) }
        #expect(try await bob.store.loadSummaries().isEmpty)
    }

    @Test func anEventSealedWithoutMessagingsLabelIsTurnedDown() async throws {
        let bob = try await makeBob()
        // As another protocol might seal its own data to the same identity, with no label of its own.
        let unlabelled = try alice.seal(Event.message("Hi").encoded(), to: bob.publicIdentity)

        await #expect(throws: IdentityError.authenticationFailed) { try await bob.messenger.receive(unlabelled) }
        #expect(try await bob.store.loadSummaries().isEmpty)
    }

    @Test func whatAMessengerSendsIsSealedWithMessagingsLabel() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        try await bob.messenger.receive(sealed(.message("Hi"), to: bob))

        let receipt = try await sent.expectNext()

        #expect(throws: IdentityError.authenticationFailed) { try alice.open(receipt.payload) }
        let opened = try alice.open(receipt.payload, authenticating: Data("messaging-event-v1".utf8))
        #expect(opened.sender == bob.publicIdentity)
    }

    @Test func somethingFromANewerVersionIsSkippedAndAcknowledged() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let event = Event(id: "future-1", group: nil, date: startDate, content: .unknown(kind: 77))

        #expect(try await bob.messenger.receive(sealed(event, to: bob)) == .unknown)
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: ["future-1"]))
    }

    // MARK: Groups

    @Test func aGroupMessageLandsInItsGroupFromAMemberAndStartsItsConversation() async throws {
        let bob = try await makeBob()
        bob.join("team", with: [alice.publicIdentity])

        let received = try await bob.messenger.receive(sealed(.message("Hi team", group: "team"), to: bob))

        guard case .message(let message) = received else {
            Issue.record("Expected a message")
            return
        }
        #expect(message.conversationID == .group("team"))
        #expect(try await bob.store.loadConversation(.group("team")) == Conversation(group: "team"))
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }

    @Test func aGroupMessageFromSomeoneNotInTheGroupWaitsUnanswered() async throws {
        let bob = try await makeBob()
        bob.join("team", with: [Identity().publicIdentity])

        let notListed = try await bob.messenger.receive(sealed(.message("Let me in", group: "team"), to: bob))
        let unknownGroup = try await bob.messenger.receive(sealed(.message("Hi", group: "unknown"), to: bob))

        #expect(notListed == .deferred)
        #expect(unknownGroup == .deferred)
        #expect(try await bob.store.loadConversation(.group("team")) == nil)
        #expect(try await bob.store.loadConversation(.group("unknown")) == nil)
        #expect(await bob.messenger.receiptItems.isEmpty)
    }

    // MARK: Changes

    /// Bob, holding a message from Alice, and the key of that message.
    private func bobWithMessage(_ text: String = "Helo", group: String? = nil) async throws -> (Person, Message.Key) {
        let bob = try await makeBob()
        if let group {
            bob.join(group, with: [alice.publicIdentity])
        }
        let event = Event.message(text, group: group, date: at(10))
        try await bob.messenger.receive(sealed(event, to: bob))
        let conversationID = group.map(Conversation.ID.group) ?? .direct(alice.fingerprint)
        return (bob, Message.ID(event.id).key(in: conversationID, by: alice.fingerprint))
    }

    @Test func anEditFromTheAuthorChangesTheText() async throws {
        let (bob, key) = try await bobWithMessage()

        let edit = Event.change(.edit(key.id, text: "Hello"), date: at(20))
        let received = try await bob.messenger.receive(sealed(edit, to: bob))

        guard case .change(let message) = received else {
            Issue.record("Expected a change")
            return
        }
        #expect(message.body.text == "Hello")
        #expect(message.editDate == at(20))
    }

    @Test func ofTwoEditsTheLaterOneCountsWhateverTheOrder() async throws {
        let (bob, key) = try await bobWithMessage()

        try await bob.messenger.receive(sealed(.change(.edit(key.id, text: "Second"), date: at(30)), to: bob))
        let first = Event.change(.edit(key.id, text: "First"), date: at(20))
        let older = try await bob.messenger.receive(sealed(first, to: bob))

        #expect(older == .unchanged)
        #expect(try await bob.store.loadMessage(key)?.body.text == "Second")
    }

    @Test func onlyTheAuthorCanEditOrDelete() async throws {
        let (bob, key) = try await bobWithMessage(group: "team")
        let carol = Identity()
        bob.join("team", with: [alice.publicIdentity, carol.publicIdentity])

        await #expect(throws: MessagingError.notEditable) {
            let edit = Event.change(.edit(key.id, text: "Mine now"), group: "team")
            try await bob.messenger.receive(sealed(edit, from: carol, to: bob))
        }
        await #expect(throws: MessagingError.notEditable) {
            try await bob.messenger.receive(sealed(.change(.deletion(key.id), group: "team"), from: carol, to: bob))
        }
        #expect(try await bob.store.loadMessage(key)?.body.text == "Helo")
    }

    @Test func aChangeNamingAnotherConversationLeavesTheMessageAlone() async throws {
        let (bob, key) = try await bobWithMessage(group: "team")
        bob.join("other", with: [alice.publicIdentity])

        let reaction = Event.change(.reaction(key.id, emoji: "👍"), group: "other")
        let arrival = try await bob.messenger.receive(sealed(reaction, to: bob))

        // In "other", the ID names a message that hasn't come.
        #expect(arrival == .deferred)
        #expect(try await bob.store.loadMessage(key)?.reactions.isEmpty == true)
    }

    @Test func aDeletionClearsTheMessageAndItsReactions() async throws {
        let (bob, key) = try await bobWithMessage()
        try await bob.messenger.react(to: key, with: "👍")

        let received = try await bob.messenger.receive(sealed(.change(.deletion(key.id)), to: bob))

        guard case .change(let message) = received else {
            Issue.record("Expected a change")
            return
        }
        #expect(message.isDeleted)
        #expect(message.body == Message.Body(text: ""))
        #expect(message.reactions.isEmpty)
        #expect(try await bob.store.unreadCount(in: .direct(alice.fingerprint)) == 0)
        let edit = Event.change(.edit(key.id, text: "Back"), date: at(99))
        let afterwards = try await bob.messenger.receive(sealed(edit, to: bob))
        #expect(afterwards == .unchanged)
    }

    @Test func aReactionIsAddedReplacedAndTakenBackInDateOrder() async throws {
        let (bob, key) = try await bobWithMessage()

        try await bob.messenger.receive(sealed(.change(.reaction(key.id, emoji: "👍"), date: at(20)), to: bob))
        try await bob.messenger.receive(sealed(.change(.reaction(key.id, emoji: "❤️"), date: at(30)), to: bob))
        let older = Event.change(.reaction(key.id, emoji: "😮"), date: at(25))
        let stale = try await bob.messenger.receive(sealed(older, to: bob))
        #expect(stale == .unchanged)
        let reactions = try await bob.store.loadMessage(key)?.reactions
        #expect(reactions == [Reaction(author: alice.fingerprint, emoji: "❤️", date: at(30))])

        try await bob.messenger.receive(sealed(.change(.reaction(key.id, emoji: nil), date: at(40)), to: bob))
        #expect(try await bob.store.loadMessage(key)?.reactions.isEmpty == true)
    }

    @Test func aChangeThatComesBeforeItsMessageIsAppliedWhenItComes() async throws {
        let bob = try await makeBob()
        let message = Event.message("Helo", date: at(10))
        let key = Message.ID(message.id).key(in: .direct(alice.fingerprint), by: alice.fingerprint)

        let edit = Event.change(.edit(key.id, text: "Hello"), date: at(20))
        let early = try await bob.messenger.receive(sealed(edit, to: bob))
        #expect(early == .deferred)

        let received = try await bob.messenger.receive(sealed(message, to: bob))
        guard case .message(let stored) = received else {
            Issue.record("Expected a message")
            return
        }
        #expect(stored.body.text == "Hello")
        #expect(try await bob.store.loadMessage(key)?.isEdited == true)
    }

    @Test func aCopyOfAChangeIsDroppedButAnsweredAgain() async throws {
        let (bob, key) = try await bobWithMessage()
        var sent = bob.sent.makeAsyncIterator()
        _ = try await nextReceipt(&sent)
        let edit = Event.change(.edit(key.id, text: "Hello"), date: at(20))

        try await bob.messenger.receive(sealed(edit, to: bob))
        #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .duplicate)

        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [edit.id]))
        #expect(try await nextReceipt(&sent) == .receipt(.delivered, ids: [edit.id]))
    }
}
