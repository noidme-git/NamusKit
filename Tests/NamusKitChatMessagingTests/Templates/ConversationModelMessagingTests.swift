import Foundation
import NamusKitChatMessaging
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitMessaging
import NamusKitUI
import Testing

/// A conversation model made over NamusKitMessaging's messenger and store, as an app makes one: what the store holds
/// shows, and what the person does reaches the store.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelMessagingTests {
    /// The people the model names: the person using the app and zebra.
    struct People: PeopleDirectory {
        var you: PersonID {
            Cast.person(Cast.you)
        }

        func author(_ person: PersonID) -> AuthorSummary {
            AuthorSummary(id: person, name: person == Cast.person(Cast.zebra) ? "Zebra" : "Someone")
        }
    }

    /// The message items the model's timeline shows, in order.
    func shown(_ model: ConversationModel) -> [MessageItem] {
        model.timeline.compactMap { item in
            guard case .message(let message) = item else { return nil }
            return message
        }
    }

    /// The model is given no offer kind: it reads offers in the one the messenger was made with.
    @Test("A model made over the messenger shows the history, a sent message as pending, and offers in its kind")
    func modelOverMessenger() async throws {
        let kind = try #require(Message.Part.Kind(rawValue: "bid"))
        let chats = try Chats(offerKind: kind)
        let chat = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("Still for sale?", in: chat.id, from: Cast.zebra, id: "q", at: 1)
        let model = ConversationModel(
            conversation: chat.id,
            messenger: chats.messenger,
            store: chats.store,
            people: People(),
            clock: ManualClock(),
            now: chats.now.closure
        )
        await model.start()
        defer { model.stop() }
        #expect(await eventually { shown(model).map(\.text) == ["Still for sale?"] })

        model.draft = "Yes"
        await model.send()
        #expect(await eventually { shown(model).last?.text == "Yes" })
        #expect(shown(model).last?.status == .pending)

        let failure = await model.makeOffer(amount: 450, currencyCode: "EUR")
        #expect(failure == nil)
        let stored = try #require(try await chats.store.loadMessages(in: chat.id, limit: 1).first)
        #expect(stored.body.part?.kind == kind)
        #expect(await eventually { shown(model).last?.offer?.isFromYou == true })
    }
}
