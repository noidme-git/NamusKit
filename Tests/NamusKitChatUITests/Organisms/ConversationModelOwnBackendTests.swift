import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI
import Testing

/// An app with a backend of its own names its conversations, people and messages in its own identifiers, and the model
/// runs on them alone: no messaging kit and no keys.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelOwnBackendTests {
    @Test("A conversation in the app's own identifiers opens, pages, sends, reacts and marks read")
    func opensPagesSendsReactsAndMarksReadInAppIDs() async throws {
        let seller = try #require(PersonID(rawValue: "u-7"))
        let listing = try #require(ConversationRecord.Subject(rawValue: "listing-42"))
        let conversation = ConversationRecord(
            id: try #require(ConversationRecord.ID(rawValue: "c-1")),
            kind: .direct,
            person: seller,
            subject: listing
        )
        // Read but for the last, so the first page holds two and the one unread.
        let messages = try (1...4).map { number in
            MessageRecord(
                key: MessageRecord.Key(
                    conversationID: conversation.id,
                    author: seller,
                    id: try #require(MessageRecord.ID(rawValue: "m-\(number)"))
                ),
                direction: .incoming,
                sentDate: at(Double(number)),
                body: MessageRecord.Body(text: "Still available"),
                isRead: number < 4
            )
        }
        let service = ScriptedConversationService(conversation: conversation, messages: messages)
        let model = makeModel(service, conversation: conversation.id, pageSize: 2)

        await model.start()
        #expect(model.conversation?.subject == listing)
        #expect(model.shownKeys == messages.suffix(3).map(\.key))
        await model.loadOlderMessages()
        #expect(model.shownKeys == messages.map(\.key))

        model.draft = "Is it still for sale?"
        await model.send()
        #expect(await eventually { model.timeline.messageItems.last?.text == "Is it still for sale?" })

        let first = messages[0].key
        await model.react(to: first, with: "👍")
        #expect(await service.calls.contains(.react(first, emoji: "👍")))
        let yours = ReactionSummary(.emoji("👍"), count: 1, includesYou: true)
        #expect(await eventually { model.timeline.messageItems.first?.reactions == [yours] })

        await model.markAllRead()
        #expect(await eventually { model.message(messages[3].key)?.isRead == true })
        #expect(model.failure == nil)
    }
}
