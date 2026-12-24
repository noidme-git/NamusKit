import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import Testing

// MARK: - Reading and typing

extension LogCoverageTests {
    @Test func readMarksLog() async {
        let service = ScriptedConversationService(messages: [
            zebraIncoming("a", at: 1, isRead: false),
            zebraIncoming("b", at: 2, isRead: false),
            zebraIncoming("c", at: 3, isRead: false)
        ])
        let model = loggedModel(service)
        await model.markRead(through: zkey("a"))
        await model.start()
        await model.markRead(through: zkey("nowhere"))
        await service.hold(.markRead)
        let marking = Task { await model.markRead(through: zkey("a")) }
        #expect(await eventually { await service.heldCount(.markRead) == 1 })
        await model.markRead(through: zkey("b"))
        await service.release(.markRead)
        await marking.value
        await service.fail(.markRead, with: ScriptedError())
        await model.markRead(through: zkey("c"))

        let empty = loggedModel(ScriptedConversationService())
        await empty.start()
        await empty.markAllRead()

        let chatToken = token(chat.id)
        expectEntry(.debug, "Not open: nothing marked read")
        expectEntry(.debug, "Nothing unread through \(token(zkey("nowhere"))): no read mark")
        expectEntry(.debug, "A read mark is on its way: the next goes through \(token(zkey("b")))")
        expectEntry(.info, "Marked 1 messages of \(chatToken) read")
        expectEntry(.error, "Couldn't mark messages of \(chatToken) read: ScriptedError")
        expectEntry(.debug, "No messages: nothing marked read")
        expectNothingPersonal()
    }

    @Test func typingLogs() async {
        let clock = ManualClock()
        let service = ScriptedConversationService()
        let model = loggedModel(service, clock: clock)
        await model.start()
        model.updateComposing(.text, by: asha.id)
        model.updateComposing(.audio, by: asha.id)
        model.updateComposing(nil, by: asha.id)
        model.updateComposing(.media, by: asha.id)
        await service.deliver(zebraIncoming("done", at: 1))
        #expect(await eventually { model.composingAuthors.isEmpty })
        model.updateComposing(.text, by: ravi.id)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(7))
        #expect(await eventually { model.composingAuthors.isEmpty })

        let ashaToken = token(asha.id)
        expectEntry(.debug, "\(ashaToken) started composing text")
        expectEntry(.debug, "\(ashaToken) is composing audio now")
        expectEntry(.debug, "\(ashaToken) stopped composing: they stopped")
        expectEntry(.debug, "\(ashaToken) stopped composing: a message from them arrived")
        expectEntry(.debug, "1 stopped composing, unheard for 7.0 seconds")
        expectNothingPersonal()
    }
}
