import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing

/// The model over NamusKitMessaging's own messenger and store, in memory: what it does reaches the store, and what
/// the store keeps shows in the timeline.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MessengerConversationServiceTests {
    let store: MessageStore
    let messenger: Messenger
    let model: ConversationModel

    init() async throws {
        let now: @Sendable () -> Date = { at(1_000) }
        store = try MessageStore(location: .inMemory, now: now)
        // An outbox that's never started holds what goes out as queued.
        let outbox = Outbox(transports: [], store: InMemoryFileStore(), now: now)
        messenger = Messenger(identity: you.identity, store: store, outbox: outbox, now: now)
        _ = try await messenger.conversation(with: asha.publicIdentity)
        model = ConversationModel(
            conversationID: chat.id,
            service: MessengerConversationService(messenger: messenger, store: store),
            people: TestPeople(),
            calendar: utc,
            clock: ManualClock(),
            now: now
        )
    }

    @Test("Opening shows the store's history, and a message the store takes in shows as it arrives")
    func historyAndArrivals() async throws {
        try await store.add(incoming("Before", id: "a", at: 1, isRead: true))
        await model.start()
        #expect(model.shownIDs == [id("a")])
        try await store.add(incoming("After", id: "b", at: 2))
        #expect(await eventually { model.shownIDs == [id("a"), id("b")] })
    }

    @Test("A message sent shows as pending while the outbox holds it")
    func send() async throws {
        await model.start()
        model.draft = "Hello"
        await model.send()
        #expect(await eventually { model.timeline.messageItems.first?.text == "Hello" })
        #expect(model.timeline.messageItems.first?.status == .pending)
        #expect(model.timeline.messageItems.first?.direction == .outgoing)
    }

    @Test("A reply quotes its message")
    func reply() async throws {
        try await store.add(incoming("Dinner?", id: "q", at: 999, isRead: true))
        await model.start()
        model.reply(to: id("q"))
        model.draft = "Yes"
        await model.send()
        #expect(await eventually { model.timeline.messageItems.last?.inReplyTo == id("q") })
        #expect(model.timeline.messageItems.last?.quote?.author == Text(verbatim: "asha"))
    }

    @Test("An edit of a message that left the device saves its new words")
    func edit() async throws {
        let sent = try await messenger.send(Message.Body(text: "Typo"), in: chat.id)
        var accepted = sent
        accepted.deliveryStates[asha.fingerprint] = .accepted
        try await store.save(accepted)
        await model.start()
        model.startEditing(sent.id)
        model.draft = "Fixed"
        await model.send()
        #expect(await eventually { model.item(sent.id.rawValue)?.text == "Fixed" })
        #expect(model.item(sent.id.rawValue)?.isEdited == true)
    }

    @Test("A reaction shows as the person's")
    func react() async throws {
        try await store.add(incoming("Nice", id: "a", at: 1, isRead: true))
        await model.start()
        await model.react(to: id("a"), with: "👍")
        #expect(await eventually {
            model.item("a")?.reactions == [ReactionSummary(.emoji("👍"), count: 1, includesYou: true)]
        })
    }

    @Test("Deleting for everyone leaves the placeholder")
    func delete() async throws {
        let sent = try await messenger.send(Message.Body(text: "Oops"), in: chat.id)
        await model.start()
        await model.delete(sent.id)
        #expect(await eventually { model.item(sent.id.rawValue)?.isDeleted == true })
    }

    @Test("Removing takes a message out of the timeline")
    func remove() async throws {
        try await store.add(incoming("Spam", id: "a", at: 1, isRead: true))
        await model.start()
        await model.removeMessage(id("a"))
        #expect(await eventually { model.timeline.isEmpty })
    }

    @Test("Marking read reaches the store")
    func markRead() async throws {
        try await store.add(incoming("New", id: "a", at: 1))
        await model.start()
        #expect(model.timeline.contains(.unreadDivider(count: 1)))
        await model.markAllRead()
        #expect(await eventually { model.message(id("a"))?.isRead == true })
        #expect(try await store.unreadCount(in: chat.id) == 0)
    }
}
