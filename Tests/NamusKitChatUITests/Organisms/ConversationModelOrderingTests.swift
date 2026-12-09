import Foundation
import NamusKitChatUI
import NamusKitMessaging
import Testing

/// Messages sent at the same moment show in the order the store keeps them, once each: a page that holds a message
/// shown already out of that order moves it to its place, at the copy shown, and reads on from before it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelOrderingTests {
    /// A conversation whose "m1" and "m2" were sent at the same moment, "m1" kept first, as a store orders them.
    func tiedHistory() -> [Message] {
        [
            incoming("0", id: "m0", at: 0, isRead: true),
            incoming("1", id: "m1", at: 1, isRead: true),
            incoming("2", id: "m2", at: 1, isRead: true),
            incoming("3", id: "m3", at: 2, isRead: true)
        ]
    }

    /// "m1" from ``tiedHistory()``, edited.
    func editedTiedMessage() -> Message {
        var edited = tiedHistory()[1]
        edited.body.text = "Edited"
        edited.editDate = at(500)
        return edited
    }

    @Test(
        "A message sent with the oldest shown and kept before it shows once when it changes, at its latest, in order",
        arguments: [false, true]
    )
    func tiedMessageChanges(duringTheRead: Bool) async {
        let service = ScriptedConversationService(messages: tiedHistory())
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.shownIDs == [id("m2"), id("m3")])
        if duringTheRead {
            await service.hold(.loadPage)
            let reading = Task { await model.loadOlderMessages() }
            #expect(await eventually { await service.heldCount(.loadPage) == 1 })
            // Reported without changing the service's history: the page brings the copy from before the edit.
            await service.publish(.messagesSaved([editedTiedMessage()], in: chat.id))
            #expect(await eventually { model.item("m1")?.text == "Edited" })
            await service.release(.loadPage)
            await reading.value
        } else {
            await service.deliver(editedTiedMessage())
            #expect(await eventually { model.item("m1")?.text == "Edited" })
            await model.loadOlderMessages()
        }
        #expect(model.shownIDs == [id("m0"), id("m1"), id("m2"), id("m3")])
        #expect(model.item("m1")?.text == "Edited")
        #expect(model.item("m1")?.isEdited == true)
    }

    @Test("Pages read on past a message shown out of the store's order, however small they are")
    func pagingPastATiedMessage() async {
        let service = ScriptedConversationService(messages: Array(tiedHistory().prefix(3)))
        let model = makeModel(service, pageSize: 1)
        await model.start()
        #expect(model.shownIDs == [id("m2")])
        await service.deliver(editedTiedMessage())
        #expect(await eventually { model.shownIDs == [id("m2"), id("m1")] })
        await model.loadOlderMessages()
        #expect(model.shownIDs == [id("m1"), id("m2")])
        await model.loadOlderMessages()
        #expect(model.shownIDs == [id("m0"), id("m1"), id("m2")])
        #expect(model.item("m1")?.text == "Edited")
    }
}
