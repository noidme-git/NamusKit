import Foundation
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Conversations about a subject: where a messenger files what a person sends, by its filing and by what each event
/// names, and what it sends in a subject's thread.
@Suite(.timeLimit(.minutes(1)))
struct MessengerSubjectTests {
    let alice = Identity()
    let carol = Identity()
    let now = TestNow(at(1_000))
    let order = Conversation.Subject("order:7")

    /// Alice's thread about the order, as Bob files it.
    var thread: Conversation.ID {
        .about(order, with: alice.fingerprint)
    }

    /// Bob, who files by subject unless a test says otherwise.
    func makeBob(
        filing: ConversationFiling = .perSubject,
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) async throws -> Person {
        try await Person.make(isSending: true, filing: filing, now: now, senderPolicy: senderPolicy)
    }

    func sealed(_ event: Event, from sender: Identity? = nil, to bob: Person) throws -> Data {
        try event.sealed(from: sender ?? alice, to: bob.publicIdentity)
    }

    /// Alice's question about the order, from a version that sends subjects.
    func question(date: Date = at(10)) -> Event {
        .about(order, .message(Message.Body(text: "Still for sale?"), inReplyTo: nil), date: date)
    }

    /// The next event Bob sends Alice.
    func nextEvent(_ sent: inout AsyncStream<Outbox.Item>.Iterator) async throws -> Event {
        try Event.open(try await sent.expectNext().payload, by: alice).event
    }

    // MARK: Filing

    @Test func perPersonFilesSubjectsInThePersonsConversation() async throws {
        let bob = try await makeBob(filing: .perPerson)

        let arrival = try await bob.messenger.receive(sealed(question(), to: bob))

        let direct = Conversation.ID.direct(alice.fingerprint)
        #expect(arrival.message?.conversationID == direct)
        #expect(try await bob.store.loadConversations(with: alice.fingerprint).map(\.id) == [direct])
    }

    @Test func perSubjectFilesBySubject() async throws {
        let bob = try await makeBob()
        let other = Conversation.Subject("order:8")

        let otherQuestion = Event.about(other, .message(Message.Body(text: "And this?"), inReplyTo: nil))

        try await bob.messenger.receive(sealed(question(), to: bob))
        try await bob.messenger.receive(sealed(otherQuestion, to: bob))
        try await bob.messenger.receive(sealed(.message("Hello"), to: bob))

        let conversations = try await bob.store.loadConversations(with: alice.fingerprint)
        #expect(conversations.map(\.id) == [.direct(alice.fingerprint), thread, .about(other, with: alice.fingerprint)])
        #expect(conversations.map(\.subject) == [nil, order, other])
        #expect(try await bob.store.loadMessages(in: thread, limit: 10).map(\.body.text) == ["Still for sale?"])
    }

    @Test func subjectConversationRefusedUnderPerPerson() async throws {
        let bob = try await makeBob(filing: .perPerson)

        await #expect(throws: MessagingError.invalidConversation) {
            try await bob.messenger.conversation(with: alice.publicIdentity, about: order)
        }
        #expect(try await bob.store.loadConversations(with: alice.fingerprint).isEmpty)
    }

    // MARK: Sending

    @Test func sendingAboutASubjectCarriesIt() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity, about: order)

        var subjects: [Conversation.Subject?] = []
        let message = try await bob.messenger.send(Message.Body(text: "Yes, still here"), in: chat.id)
        subjects.append(try await nextEvent(&sent).subject)
        try await bob.messenger.react(to: message.key, with: "👍")
        subjects.append(try await nextEvent(&sent).subject)
        try await bob.messenger.edit(message.key, text: "Yes, it's still here")
        subjects.append(try await nextEvent(&sent).subject)
        try await bob.messenger.delete(message.key)
        subjects.append(try await nextEvent(&sent).subject)

        #expect(chat.id == thread)
        #expect(message.conversationID == thread)
        #expect(subjects == [order, order, order, order])
    }

    @Test func receiptsCarryNoSubject() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let question = question()

        try await bob.messenger.receive(sealed(question, to: bob))
        let delivered = try await nextEvent(&sent)
        try await bob.messenger.markRead(through: Message.ID(question.id).key(in: thread, by: alice.fingerprint))
        let read = try await nextEvent(&sent)

        #expect(delivered.content == .receipt(.delivered, ids: [question.id]))
        #expect(read.content == .receipt(.read, ids: [question.id]))
        #expect(delivered.subject == nil)
        #expect(read.subject == nil)
        // Hers, which carry none either, count for what Bob sent in the thread.
        let answer = try await bob.messenger.send(Message.Body(text: "Yes"), in: thread)
        _ = try await sent.expectNext()
        try await bob.messenger.receive(sealed(.receipt(.delivered, for: [answer.id]), to: bob))
        #expect(try await bob.store.loadMessage(answer.key)?.deliveryStates[alice.fingerprint] == .delivered)
    }

    // MARK: Earlier versions, which send no subject

    @Test func olderPhoneReactionFindsSubjectMessage() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity, about: order)
        let offer = try await bob.messenger.send(Message.Body(text: "It's 500"), in: chat.id)
        _ = try await sent.expectNext()

        let arrival = try await bob.messenger.receive(sealed(.change(.reaction(offer.id, emoji: "👍")), to: bob))

        #expect(arrival.message?.key == offer.key)
        #expect(try await bob.store.loadMessage(offer.key)?.reactions.map(\.emoji) == ["👍"])
        #expect(try await bob.store.loadConversation(.direct(alice.fingerprint)) == nil)
    }

    @Test func olderPhoneReplyJoinsSubjectThread() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity, about: order)
        let offer = try await bob.messenger.send(Message.Body(text: "It's 500"), in: chat.id)
        _ = try await sent.expectNext()

        let answer = Event.message("Would you take 400?", inReplyTo: offer.id)

        let reply = try await bob.messenger.receive(sealed(answer, to: bob))
        let aside = try await bob.messenger.receive(sealed(.message("Also, hello"), to: bob))

        #expect(reply.message?.conversationID == thread)
        #expect(aside.message?.conversationID == .direct(alice.fingerprint))
    }

    @Test func olderPhoneEditFindsSubjectMessage() async throws {
        let bob = try await makeBob()
        var sent = bob.sent.makeAsyncIterator()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity, about: order)
        let offer = try await bob.messenger.send(Message.Body(text: "It's 500"), in: chat.id)
        _ = try await sent.expectNext()
        let reply = Event.message("Would you take 400?", date: at(100), inReplyTo: offer.id)
        try await bob.messenger.receive(sealed(reply, to: bob))

        let edit = Event.change(.edit(Message.ID(reply.id), text: "Would you take 450?"), date: at(200))
        let arrival = try await bob.messenger.receive(sealed(edit, to: bob))

        #expect(arrival.message?.conversationID == thread)
        #expect(arrival.message?.body.text == "Would you take 450?")
    }

    @Test func heldChangeReleasedBySubjectMessage() async throws {
        let bob = try await makeBob()
        let question = question(date: at(10))
        // Her edit, from a version that sends no subject, overtakes the message, so it waits with her.
        let edit = Event.change(.edit(Message.ID(question.id), text: "Still for sale, the blue one?"), date: at(20))
        #expect(try await bob.messenger.receive(sealed(edit, to: bob)) == .deferred)

        let arrival = try await bob.messenger.receive(sealed(question, to: bob))

        #expect(arrival.message?.conversationID == thread)
        #expect(arrival.message?.body.text == "Still for sale, the blue one?")
    }

    @Test func lookupNeverLeavesThePerson() async throws {
        let bob = try await makeBob()
        let carols = Event.about(order, .message(Message.Body(text: "Is it still there?"), inReplyTo: nil))
        try await bob.messenger.receive(sealed(carols, from: carol, to: bob))
        let named = Message.ID(carols.id)

        let reaction = try await bob.messenger.receive(sealed(.change(.reaction(named, emoji: "👍")), to: bob))
        let reply = try await bob.messenger.receive(sealed(.message("Me too", inReplyTo: named), to: bob))

        #expect(reaction == .deferred)
        let carolsMessage = named.key(in: .about(order, with: carol.fingerprint), by: carol.fingerprint)
        #expect(try await bob.store.loadMessage(carolsMessage)?.reactions.isEmpty == true)
        #expect(reply.message?.conversationID == .direct(alice.fingerprint))
    }

    // MARK: Requests

    @Test func acceptingOneRequestAcceptsThePerson() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        let question = question(date: at(10))
        let hello = Event.message("Hello", date: at(20))
        try await bob.messenger.receive(sealed(question, to: bob))
        try await bob.messenger.receive(sealed(hello, to: bob))
        #expect(await bob.messenger.receiptItems.isEmpty)

        try await bob.messenger.acceptRequest(thread)

        let conversations = try await bob.store.loadConversations(with: alice.fingerprint)
        #expect(conversations.map(\.id) == [.direct(alice.fingerprint), thread])
        #expect(conversations.allSatisfy { !$0.isRequest })
        #expect(try await nextEvent(&sent).content == .receipt(.delivered, ids: [hello.id, question.id]))
    }

    @Test func anAcceptedPersonsNewThreadIsNoRequest() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        try await bob.messenger.receive(sealed(question(date: at(10)), to: bob))
        try await bob.messenger.acceptRequest(thread)
        _ = try await sent.expectNext()
        let other = Conversation.Subject("order:8")
        let otherQuestion = Event.about(other, .message(Message.Body(text: "And this?"), inReplyTo: nil), date: at(20))

        try await bob.messenger.receive(sealed(otherQuestion, to: bob))

        #expect(try await bob.store.loadConversation(.about(other, with: alice.fingerprint))?.isRequest == false)
        #expect(try await nextEvent(&sent).content == .receipt(.delivered, ids: [otherQuestion.id]))
    }

    @Test func someoneThisDeviceStartedAConversationWithIsAccepted() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        // Bob started the conversation with Alice himself, so her thread about the order is no request.
        _ = try await bob.messenger.conversation(with: alice.publicIdentity)
        let question = question(date: at(10))

        try await bob.messenger.receive(sealed(question, to: bob))

        #expect(try await bob.store.loadConversation(thread)?.isRequest == false)
        #expect(try await nextEvent(&sent).content == .receipt(.delivered, ids: [question.id]))
    }

    @Test func whatAnAcceptedPersonSendsIsAnsweredWhereverItsFiled() async throws {
        let bob = try await makeBob { _ in .holdAsRequest }
        var sent = bob.sent.makeAsyncIterator()
        try await bob.messenger.receive(sealed(question(date: at(10)), to: bob))
        try await bob.messenger.acceptRequest(thread)
        _ = try await sent.expectNext()
        // Of a kind this version doesn't know, about a subject with no thread here: nothing is filed, but it's hers.
        let future = Event.about(Conversation.Subject("order:9"), .unknown(kind: 99), date: at(20))

        #expect(try await bob.messenger.receive(sealed(future, to: bob)) == .unknown)
        #expect(try await nextEvent(&sent).content == .receipt(.delivered, ids: [future.id]))
    }
}

extension Messenger.Arrival {
    /// The message a new message or a change left, or nil for anything else.
    var message: Message? {
        switch self {
        case .message(let message), .change(let message): message
        case .deferred, .receipts, .duplicate, .unchanged, .refused, .unknown: nil
        }
    }
}
