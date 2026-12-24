import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import Testing

/// Read marks go through the service only when something from others is unread, one at a time, the latest asked
/// last.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelReadingTests {
    /// The `markRead` calls `service` was given.
    func readMarks(_ service: ScriptedConversationService) async -> [ScriptedConversationService.Call] {
        await service.calls.filter { if case .markRead = $0 { true } else { false } }
    }

    @Test("Marking read through a message marks what came before it too, and shows them read")
    func marksThrough() async {
        let service = ScriptedConversationService(messages: [
            incoming("One", id: "1", at: 1),
            incoming("Two", id: "2", at: 2),
            incoming("Three", id: "3", at: 3)
        ])
        let model = makeModel(service)
        await model.start()
        await model.markRead(through: key("2"))
        #expect(await readMarks(service) == [.markRead(through: key("2"))])
        #expect(await eventually { model.message(key("2"))?.isRead == true })
        #expect(model.message(key("1"))?.isRead == true)
        #expect(model.message(key("3"))?.isRead == false)
    }

    @Test("The unread line stays while the person reads")
    func unreadLineStays() async {
        let service = ScriptedConversationService(messages: [incoming("New", id: "1", at: 1)])
        let model = makeModel(service)
        await model.start()
        await model.markAllRead()
        #expect(await eventually { model.message(key("1"))?.isRead == true })
        #expect(model.timeline.contains(.unreadDivider(count: 1)))
    }

    @Test("Nothing unread through a message sends no mark")
    func nothingUnread() async {
        let service = ScriptedConversationService(messages: [
            incoming("Read", id: "1", at: 1, isRead: true),
            outgoing("Mine", id: "2", at: 2),
            incoming("", id: "3", at: 3, isDeleted: true),
            incoming("New", id: "4", at: 4)
        ])
        let model = makeModel(service)
        await model.start()
        await model.markRead(through: key("3"))
        await model.markRead(through: key("nowhere"))
        #expect(await readMarks(service).isEmpty)
    }

    @Test("Marking everything read marks through the newest message, even the person's own")
    func markAllRead() async {
        let service = ScriptedConversationService(messages: [
            incoming("New", id: "1", at: 1),
            outgoing("Mine", id: "2", at: 2)
        ])
        let model = makeModel(service)
        await model.start()
        await model.markAllRead()
        #expect(await readMarks(service) == [.markRead(through: key("2", from: you))])
    }

    @Test("An empty conversation has nothing to mark")
    func markAllReadEmpty() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        await model.markAllRead()
        #expect(await readMarks(service).isEmpty)
    }

    @Test("Marks asked for while one is on its way go after it, once, through the latest asked")
    func coalesces() async {
        let messages = (1...4).map { incoming("\($0)", id: "\($0)", at: Double($0)) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service)
        await model.start()
        await service.hold(.markRead)
        let first = Task { await model.markRead(through: key("1")) }
        #expect(await eventually { await service.heldCount(.markRead) == 1 })
        await model.markRead(through: key("3"))
        await model.markRead(through: key("2"))
        await service.release(.markRead)
        await first.value
        #expect(await readMarks(service) == [.markRead(through: key("1")), .markRead(through: key("3"))])
    }

    @Test("A mark that fails is logged, not shown, and the next one goes")
    func failedMark() async {
        let service = ScriptedConversationService(messages: [incoming("New", id: "1", at: 1)])
        let model = makeModel(service)
        await model.start()
        await service.fail(.markRead, with: ScriptedError())
        await model.markRead(through: key("1"))
        #expect(model.failure == nil)
        await model.markRead(through: key("1"))
        #expect(await readMarks(service).count == 2)
    }

    @Test("Nothing is marked before the model opens, or after it stops")
    func notOpen() async {
        let service = ScriptedConversationService(messages: [incoming("New", id: "1", at: 1)])
        let model = makeModel(service)
        await model.markRead(through: key("1"))
        await model.start()
        model.stop()
        await model.markRead(through: key("1"))
        #expect(await readMarks(service).isEmpty)
    }
}
