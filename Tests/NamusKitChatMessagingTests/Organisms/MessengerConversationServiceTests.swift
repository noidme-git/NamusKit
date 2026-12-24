import Foundation
@testable import NamusKitChatMessaging
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitMessaging
import NamusKitSync
import NamusKitUI
import Testing

/// The conversation screens' service over NamusKitMessaging's own messenger and store, in memory: what the store keeps
/// reads as records, and what the screen does reaches the store by the key it names.
@Suite(.timeLimit(.minutes(1)))
struct MessengerConversationServiceTests {
    let chats: Chats
    let service: MessengerConversationService

    init() throws {
        chats = try Chats()
        service = MessengerConversationService(messenger: chats.messenger, store: chats.store)
    }

    @Test("A message reads as a record: its key, dates, status, files, reactions and reply")
    func mapsMessagesToRecords() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("Asked", in: chat.id, from: Cast.zebra, id: "q", at: 1, isRead: true)
        chats.now.advance(by: 2)
        var sent = try await chats.messenger.send(
            Message.Body(
                text: "Here",
                attachments: [Message.Attachment(reference: "r-1", contentType: "image/jpeg", byteCount: 9, name: "a")]
            ),
            in: chat.id,
            inReplyTo: Message.ID(rawValue: "q")
        )
        sent.deliveryStates[Cast.zebra.fingerprint] = .delivered
        sent.reactions = [Reaction(author: Cast.zebra.fingerprint, emoji: "👍", date: at(5))]
        try await chats.store.save(sent)

        let page = try await service.loadMessages(in: ConversationRecord.ID(chat.id), before: nil, limit: 10)
        let record = try #require(page.last)
        #expect(record.key.conversationID.rawValue == "direct:" + Cast.zebra.fingerprint.hexEncodedString())
        #expect(record.key.author.rawValue == Cast.you.fingerprint.hexEncodedString())
        #expect(record.key.id.rawValue == sent.id.rawValue)
        #expect(record.direction == .outgoing)
        #expect(record.sentDate == sent.sentDate)
        #expect(record.historyDate == sent.historyDate)
        #expect(record.status == .delivered)
        #expect(record.inReplyTo == recordID("q"))
        #expect(record.body.attachments == [
            MessageRecord.Attachment(reference: "r-1", contentType: "image/jpeg", byteCount: 9, name: "a")
        ])
        #expect(record.reactions.map(\.author.rawValue) == [Cast.zebra.fingerprint.hexEncodedString()])
        #expect(page.first?.direction == .incoming)
        #expect(page.first?.status == nil)
    }

    @Test("A conversation about a subject reads as a direct one with its person and that subject")
    func aboutConversationMapsToDirectWithSubject() async throws {
        let chats = try Chats(filing: .perSubject)
        let service = MessengerConversationService(messenger: chats.messenger, store: chats.store)
        let chat = try await chats.conversation(with: Cast.zebra, about: "item:42")

        let record = try #require(try await service.loadConversation(ConversationRecord.ID(chat.id)))
        #expect(record.kind == .direct)
        #expect(record.person == Cast.person(Cast.zebra))
        #expect(record.subject?.rawValue == "item:42")
        #expect(Conversation.ID(record.id) == chat.id)
    }

    @Test("Identifiers no NamusKitMessaging conversation or message has throw")
    func unknownIDsThrow() async throws {
        let unknown = try #require(ConversationRecord.ID(rawValue: "c-1"))
        await #expect(throws: MessagingError.conversationNotFound) {
            try await service.loadConversation(unknown)
        }
        await #expect(throws: MessagingError.conversationNotFound) {
            try await service.send(MessageRecord.Body(text: "Hi"), in: unknown, inReplyTo: nil)
        }
        let chat = try await chats.conversation(with: Cast.zebra)
        let foreign = MessageRecord.Key(
            conversationID: ConversationRecord.ID(chat.id),
            author: try #require(PersonID(rawValue: "u-7")),
            id: recordID("m-1")
        )
        await #expect(throws: MessagingError.messageNotFound) {
            try await service.react(to: foreign, with: "👍")
        }
        await #expect(throws: MessagingError.messageNotFound) {
            try await service.delete(foreign)
        }
    }

    @Test("An action reaches the message its key names, not another author's with the same identifier")
    func actsOnTheKeyItIsGiven() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        let theirs = try await chats.receive("Theirs", in: chat.id, from: Cast.zebra, id: "same", at: 1, isRead: true)
        let ours = try await chats.receive("Ours", in: chat.id, from: Cast.you, id: "same", at: 2)

        try await service.react(to: MessageRecord.Key(theirs.key), with: "👍")
        #expect(try await chats.store.loadMessage(theirs.key)?.reactions.map(\.emoji) == ["👍"])
        #expect(try await chats.store.loadMessage(ours.key)?.reactions == [])

        try await service.removeMessage(MessageRecord.Key(ours.key))
        #expect(try await chats.store.loadMessage(ours.key) == nil)
        #expect(try await chats.store.loadMessage(theirs.key) != nil)
    }

    @Test("A part of the offer kind reads as the record's offer, and another kind's stays as it is")
    func offerPartMapsToRecordOffer() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        let offerID = try #require(Message.Offer.ID(rawValue: "o-1"))
        let offer = try #require(Message.Offer(
            id: offerID,
            step: .counter,
            amount: 4_000,
            currencyCode: "INR",
            subject: Conversation.Subject(rawValue: "item:7"),
            expirationDate: at(3_600)
        ))
        try await chats.receive("Countered", in: chat.id, from: Cast.zebra, id: "o", at: 1, part: offer.part())
        let itemKind = try #require(Message.Part.Kind(rawValue: "item"))
        let other = try #require(Message.Part(kind: itemKind, version: 2, payload: Data([1])))
        try await chats.receive("Shared", in: chat.id, from: Cast.zebra, id: "p", at: 2, part: other)

        let page = try await service.loadMessages(in: ConversationRecord.ID(chat.id), before: nil, limit: 10)
        let step = try #require(page.first?.body.offer)
        #expect(step.id.rawValue == "o-1")
        #expect(step.step == .counter)
        #expect(step.amount == 4_000)
        #expect(step.currencyCode == "INR")
        #expect(step.subject?.rawValue == "item:7")
        #expect(step.expirationDate == at(3_600))
        #expect(page.first?.body.part == nil)
        #expect(page.first?.body.text == "Countered")
        #expect(page.last?.body.offer == nil)
        #expect(page.last?.body.part == MessageRecord.Part(kind: "item", version: 2, payload: Data([1])))
    }

    @Test("A part of the offer kind in a version this kit doesn't read leaves its words to stand for it")
    func unknownOfferVersionStaysText() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        let newer = try #require(Message.Part(kind: Message.Offer.defaultKind, version: 9, payload: Data([0])))
        try await chats.receive("Offered 450", in: chat.id, from: Cast.zebra, id: "o", at: 1, part: newer)

        let record = try #require(try await service.loadMessages(
            in: ConversationRecord.ID(chat.id),
            before: nil,
            limit: 10
        ).first)
        #expect(record.body.offer == nil)
        #expect(record.body.part == nil)
        #expect(record.body.text == "Offered 450")
    }

    @Test("An offer sent goes as a part of the messenger's offer kind, with its words standing for it")
    func sentOfferCarriesPartAndFallback() async throws {
        let kind = try #require(Message.Part.Kind(rawValue: "bid"))
        let chats = try Chats(offerKind: kind)
        let service = MessengerConversationService(messenger: chats.messenger, store: chats.store, offerKind: kind)
        let chat = try await chats.conversation(with: Cast.zebra)
        let offer = try #require(
            MessageRecord.Offer(id: MessageRecord.Offer.ID(), step: .make, amount: 450, currencyCode: "EUR")
        )

        let sent = try await service.send(
            MessageRecord.Body(text: "Offered €450", offer: offer),
            in: ConversationRecord.ID(chat.id),
            inReplyTo: nil
        )
        #expect(sent.body.offer == offer)
        let stored = try #require(try await chats.store.loadMessages(in: chat.id, limit: 1).first)
        #expect(stored.body.text == "Offered €450")
        let part = try #require(stored.body.part)
        #expect(part.kind == kind)
        #expect(Message.Offer(part, kind: kind)?.amount == 450)
    }

    @Test("Editing a step of an offer is the screen's own refusal")
    func editingAnOfferIsNotAllowed() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        let offer = try #require(
            MessageRecord.Offer(id: MessageRecord.Offer.ID(), step: .make, amount: 450, currencyCode: "EUR")
        )
        let sent = try await service.send(
            MessageRecord.Body(text: "Offered €450", offer: offer),
            in: ConversationRecord.ID(chat.id),
            inReplyTo: nil
        )
        await #expect(throws: ConversationError.notAllowed(.edit)) {
            try await service.edit(sent.key, text: "Offered €400")
        }
    }

    @Test("The stream reports the conversation's changes as records, and no other conversation's")
    func updatesAreRecords() async throws {
        let chat = try await chats.conversation(with: Cast.zebra)
        let other = try await chats.conversation(with: Cast.yak)
        let updates = await service.updates(in: ConversationRecord.ID(chat.id))
        try await chats.receive("Elsewhere", in: other.id, from: Cast.yak, id: "e", at: 1)
        let message = try await chats.receive("Here", in: chat.id, from: Cast.zebra, id: "h", at: 2)
        try await chats.store.removeMessage(message.key)

        var saved: [MessageRecord] = []
        var removed: [MessageRecord.Key] = []
        for await change in updates {
            switch change {
            case .messagesSaved(let records): saved += records
            case .messagesRemoved(let keys): removed += keys
            case .conversationSaved, .conversationRemoved: continue
            }
            if !removed.isEmpty { break }
        }
        #expect(saved.map(\.body.text) == ["Here"])
        #expect(removed == [MessageRecord.Key(message.key)])
    }
}
