import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import Testing

/// Older messages come a page at a time, above those shown, and as many pages as it takes to reach a quoted message.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelPagingTests {
    /// A conversation of `count` read messages, "m0" oldest, a second apart.
    func history(_ count: Int) -> [MessageRecord] {
        (0..<count).map { incoming("\($0)", id: "m\($0)", at: Double($0), isRead: true) }
    }

    @Test("An older page shows above, until there are no more")
    func pages() async {
        let service = ScriptedConversationService(messages: history(5))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.shownIDs == [id("m3"), id("m4")])
        await model.loadOlderMessages()
        #expect(model.shownIDs == [id("m1"), id("m2"), id("m3"), id("m4")])
        #expect(model.hasOlderMessages)
        await model.loadOlderMessages()
        #expect(model.shownIDs == (0..<5).map { id("m\($0)") })
        #expect(!model.hasOlderMessages)
        #expect(!model.isLoadingOlderMessages)
        let calls = await service.calls
        #expect(calls.contains(.loadPage(before: key("m3"), limit: 2)))
        #expect(calls.contains(.loadPage(before: key("m1"), limit: 2)))
    }

    @Test("With no older messages, nothing is read")
    func noMore() async {
        let service = ScriptedConversationService(messages: history(1))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await model.loadOlderMessages()
        #expect(await service.calls.filter { if case .loadPage = $0 { true } else { false } }.count == 1)
    }

    @Test("A second request while a page is read does nothing")
    func oneAtATime() async {
        let service = ScriptedConversationService(messages: history(6))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadPage)
        let first = Task { await model.loadOlderMessages() }
        #expect(await eventually { model.isLoadingOlderMessages })
        await model.loadOlderMessages()
        await service.release(.loadPage)
        await first.value
        #expect(model.shownIDs.count == 4)
        #expect(await service.calls.filter { if case .loadPage = $0 { true } else { false } }.count == 2)
    }

    @Test("A page that can't be read leaves a failure, and the next try reads it")
    func failedPage() async {
        let service = ScriptedConversationService(messages: history(4))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.fail(.loadPage, with: ScriptedError())
        await model.loadOlderMessages()
        #expect(model.failure?.operation == .loadOlderMessages)
        #expect(!model.isLoadingOlderMessages)
        #expect(model.shownIDs.count == 2)
        await model.loadOlderMessages()
        #expect(model.shownIDs.count == 4)
    }

    @Test("Nothing is read before the model opens")
    func notOpen() async {
        let service = ScriptedConversationService(messages: history(4))
        let model = makeModel(service)
        await model.loadOlderMessages()
        #expect(await service.calls.isEmpty)
    }

    @Test("Reading through a message reads pages until it shows")
    func throughAMessage() async {
        let service = ScriptedConversationService(messages: history(10))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(await model.loadOlderMessages(through: key("m3")))
        #expect(model.shownIDs.first == id("m2"))
        #expect(await model.loadOlderMessages(through: key("m8")))
    }

    @Test("Reading through a message that isn't in the history stops at its start")
    func throughAMissingMessage() async {
        let service = ScriptedConversationService(messages: history(5))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(await model.loadOlderMessages(through: key("nowhere")) == false)
        #expect(!model.hasOlderMessages)
    }

    @Test("Reading through a message stops after 20 pages")
    func throughAMessageIsBounded() async {
        let service = ScriptedConversationService(messages: history(100))
        let model = makeModel(service, pageSize: 1)
        await model.start()
        #expect(await model.loadOlderMessages(through: key("m0")) == false)
        #expect(model.shownIDs.count == 21)
    }
}
