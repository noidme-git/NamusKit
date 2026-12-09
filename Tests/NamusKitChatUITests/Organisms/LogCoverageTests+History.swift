import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitMessaging
import NamusKitTesting
import Testing

// MARK: - Reading history while it changes

extension LogCoverageTests {
    @Test func changesDuringReadsLog() async {
        let older = zebraIncoming("older", at: -5_000)
        let service = ScriptedConversationService(
            messages: [older] + (0..<6).map { zebraIncoming("m\($0)", at: Double($0)) }
        )
        let model = loggedModel(service, pageSize: 2)
        await model.start()

        await service.hold(.loadPage)
        let reading = Task { await model.loadOlderMessages() }
        #expect(await eventually { await service.heldCount(.loadPage) == 1 })
        var edited = zebraIncoming("m3", at: 3)
        edited.body.text = "zebra edited"
        await service.publish(.messagesSaved([edited], in: chat.id))
        await service.publish(.messagesRemoved([zid("m2")], from: chat.id))
        await service.deliver(zebraIncoming("marker", at: 100))
        #expect(await eventually { model.item("zebra-marker") != nil })
        await service.release(.loadPage)
        await reading.value

        await service.hold(.loadMessages)
        await service.deliver(zebraIncoming("reply", at: 200, inReplyTo: zid("older")))
        #expect(await eventually { await service.heldCount(.loadMessages) == 1 })
        var editedOlder = older
        editedOlder.body.text = "zebra older, edited"
        await service.publish(.messagesSaved([editedOlder], in: chat.id))
        await service.deliver(zebraIncoming("second marker", at: 300))
        #expect(await eventually { model.item("zebra-second marker") != nil })
        await service.release(.loadMessages)
        #expect(await eventually { model.item("zebra-reply")?.quote != nil })

        expectEntry(.debug, "Held 1 changes to messages beyond those shown until the read under way ends")
        expectEntry(.debug, "Held 1 removals until the read under way ends")
        expectEntry(.debug, "Laid 2 changes that came while reading over the older messages read")
        expectEntry(.debug, "Looked up 1 quoted messages: 1 found, 1 changed or removed while looked up")
        expectNothingPersonal()
    }

    @Test func pagesHoldingMessagesShownLog() async {
        // "m1" and "m2" were sent at the same moment, "m1" kept first.
        let service = ScriptedConversationService(
            messages: [zebraIncoming("m0", at: 0), zebraIncoming("m1", at: 1), zebraIncoming("m2", at: 1)]
        )
        let model = loggedModel(service, pageSize: 1)
        await model.start()
        var edited = zebraIncoming("m1", at: 1)
        edited.body.text = "zebra edited"
        await service.deliver(edited)
        #expect(await eventually { model.item("zebra-m1") != nil })
        await model.loadOlderMessages()

        expectEntry(.debug, "Moved 1 messages shown out of the store's order to their place in the page read")
        expectNothingPersonal()
    }

    @Test func jumpsThatReadNoPageLog() async {
        let service = ScriptedConversationService(
            messages: (0..<4).map { zebraIncoming("m\($0)", at: Double($0)) }
                + [zebraIncoming("lost", at: 10, inReplyTo: zid("gone"))]
        )
        let model = loggedModel(service, pageSize: 2)
        await model.start()
        _ = await model.loadOlderMessages(through: zid("gone"))

        // The history keeps the original before the messages shown, though it's dated after them.
        let unsorted = ScriptedConversationService(messages: [
            zebraIncoming("original", at: 50),
            zebraIncoming("a", at: 10),
            zebraIncoming("b", at: 20, inReplyTo: zid("original"))
        ])
        let other = loggedModel(unsorted, pageSize: 2)
        await other.start()
        _ = await other.loadOlderMessages(through: zid("original"))

        expectEntry(.debug, "Message \(token(zid("gone"))) isn't in the conversation: no page reaches it")
        expectEntry(.debug, "Message \(token(zid("original"))) is no longer among those shown: no page reaches it")
        expectNothingPersonal()
    }
}
