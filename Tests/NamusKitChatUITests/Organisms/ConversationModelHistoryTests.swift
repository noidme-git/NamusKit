import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import NamusKitUI
import SwiftUI
import Testing

/// Reading older history, as pages and as the messages replies quote, while the conversation keeps changing: a reply
/// waits for its quote without showing it unavailable, a change that comes during a read shows over the older copy
/// the read brings, and stopping or letting the model go ends what it was reading.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelHistoryTests {
    /// A conversation of `count` read messages, "m0" oldest, a second apart.
    func history(_ count: Int) -> [MessageRecord] {
        (0..<count).map { incoming("\($0)", id: "m\($0)", at: Double($0), isRead: true) }
    }

    /// The pages `service` was asked for.
    func pageReads(_ service: ScriptedConversationService) async -> Int {
        await service.calls.count { if case .loadPage = $0 { true } else { false } }
    }

    /// Delivers a marker message and waits for it to show, so every change reported before it has been applied.
    func applyChangesSoFar(_ service: ScriptedConversationService, _ model: ConversationModel) async -> Bool {
        await service.deliver(incoming("Marker", id: "marker", at: 1_000, isRead: true))
        return await eventually { model.shownIDs.last == id("marker") }
    }

    // MARK: A new reply's quote

    @Test("A new reply to a message beyond those shown shows no quote, never an unavailable one, until it's found")
    func newReplyWaitsForItsQuote() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [older] + history(3))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadMessages)
        await service.deliver(incoming("Re", id: "r", at: 10, inReplyTo: id("older")))
        #expect(await eventually { model.item("r") != nil })
        #expect(model.item("r")?.inReplyTo == nil)
        #expect(model.item("r")?.quote == nil)
        #expect(await eventually { await service.heldCount(.loadMessages) == 1 })
        await settle()
        #expect(model.item("r")?.quote == nil)
        await service.release(.loadMessages)
        let quote = QuoteSummary(older, author: TestPeople().author(older.key.author))
        #expect(await eventually { model.item("r")?.quote == quote })
        #expect(model.item("r")?.inReplyTo == older.key)
    }

    // MARK: Changes during a read

    @Test("Changes that come while a page is read show over the copies it brings, and arrivals within it show too")
    func changesDuringAPage() async {
        let service = ScriptedConversationService(messages: history(6))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.shownIDs == [id("m4"), id("m5")])
        await service.hold(.loadPage)
        let reading = Task { await model.loadOlderMessages() }
        #expect(await eventually { await service.heldCount(.loadPage) == 1 })
        // Reported without changing the service's history, as a store does once it has read the page.
        var edited = history(6)[3]
        edited.body.text = "Edited"
        edited.isEdited = true
        await service.publish(.messagesSaved([edited]))
        await service.publish(.messagesRemoved([key("m2")]))
        await service.publish(.messagesSaved([incoming("Between", id: "between", at: 2.5, isRead: true)]))
        await service.publish(.messagesSaved([incoming("Too old", id: "old", at: 0.5, isRead: true)]))
        #expect(await applyChangesSoFar(service, model))
        await service.release(.loadPage)
        await reading.value
        #expect(model.shownIDs == [id("between"), id("m3"), id("m4"), id("m5"), id("marker")])
        #expect(model.item("m3")?.text == "Edited")
        #expect(model.item("m3")?.isEdited == true)
        #expect(model.hasOlderMessages)
    }

    @Test("A reply that arrives within a page while it's read has its quote looked up")
    func replyArrivingDuringAPage() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [older] + history(6))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadPage)
        let reading = Task { await model.loadOlderMessages() }
        #expect(await eventually { await service.heldCount(.loadPage) == 1 })
        let reply = incoming("Re", id: "r", at: 2.5, inReplyTo: id("older"), isRead: true)
        await service.publish(.messagesSaved([reply]))
        #expect(await applyChangesSoFar(service, model))
        await service.release(.loadPage)
        await reading.value
        let quote = QuoteSummary(older, author: TestPeople().author(older.key.author))
        #expect(await eventually { model.item("r")?.quote == quote })
    }

    @Test("A quoted message that changes while it's looked up shows at its latest")
    func quoteChangesDuringItsLookup() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [older] + history(3))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadMessages)
        await service.deliver(incoming("Re", id: "r", at: 10, inReplyTo: id("older")))
        #expect(await eventually { await service.heldCount(.loadMessages) == 1 })
        var edited = older
        edited.body.text = "Edited way back"
        edited.isEdited = true
        await service.publish(.messagesSaved([edited]))
        #expect(await applyChangesSoFar(service, model))
        await service.release(.loadMessages)
        #expect(await eventually {
            model.item("r")?.quote?.content
                == .available(kind: .text, excerpt: Text(verbatim: "Edited way back"), thumbnail: nil)
        })
    }

    @Test("A quoted message removed while it's looked up shows unavailable, and no page is read to reach it")
    func quoteRemovedDuringItsLookup() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [older] + history(3))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadMessages)
        await service.deliver(incoming("Re", id: "r", at: 10, inReplyTo: id("older")))
        #expect(await eventually { await service.heldCount(.loadMessages) == 1 })
        await service.publish(.messagesRemoved([key("older")]))
        #expect(await applyChangesSoFar(service, model))
        await service.release(.loadMessages)
        #expect(await eventually { model.item("r")?.quote?.content == .unavailable })
        #expect(await model.loadOlderMessages(through: key("older")) == false)
        #expect(await pageReads(service) == 1)
    }

    // MARK: Jumping to a quoted message

    @Test("Jumping to a quoted message the lookup didn't find reads no page")
    func jumpToAMissingQuote() async {
        let service = ScriptedConversationService(
            messages: history(5) + [incoming("Re", id: "r", at: 10, inReplyTo: id("gone"), isRead: true)]
        )
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.hasOlderMessages)
        #expect(model.item("r")?.quote?.content == .unavailable)
        #expect(await model.loadOlderMessages(through: key("gone")) == false)
        #expect(await pageReads(service) == 1)
        #expect(model.shownIDs == [id("m4"), id("r")])
    }

    @Test("Jumping to a quoted message whose lookup failed reads pages until it shows, and its reply quotes it then")
    func jumpAfterAFailedLookup() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(
            messages: [older] + history(4) + [incoming("Re", id: "r", at: 10, inReplyTo: id("older"), isRead: true)]
        )
        await service.fail(.loadMessages, with: ScriptedError())
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.item("r")?.quote?.content == .unavailable)
        #expect(model.item("r")?.inReplyTo == nil)
        #expect(await model.loadOlderMessages(through: older.key))
        #expect(model.shownIDs.first == id("older"))
        #expect(model.item("r")?.inReplyTo == older.key)
        #expect(model.item("r")?.quote == QuoteSummary(older, author: TestPeople().author(older.key.author)))
    }

    @Test("Jumping to a quoted message dated after the oldest shown, yet not among them, reads no page")
    func jumpToAQuoteWithinThoseShown() async {
        // The history keeps the original before the messages shown, though it's dated after them.
        let service = ScriptedConversationService(messages: [
            incoming("Original", id: "q", at: 50, isRead: true),
            incoming("A", id: "a", at: 10, isRead: true),
            incoming("Re", id: "b", at: 20, inReplyTo: id("q"), isRead: true)
        ])
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.shownIDs == [id("a"), id("b")])
        #expect(model.hasOlderMessages)
        #expect(model.item("b")?.quote?.content != .unavailable)
        #expect(await model.loadOlderMessages(through: key("q")) == false)
        #expect(await pageReads(service) == 1)
    }

    @Test("Jumping to a quoted message its author's clock dates after those shown, though it's older, reads to it")
    func jumpByHistory() async {
        let service = ScriptedConversationService(messages: [
            incoming("Original", id: "q", at: 50, inHistoryAt: 5, isRead: true),
            incoming("A", id: "a", at: 10, isRead: true),
            incoming("Re", id: "b", at: 20, inReplyTo: id("q"), isRead: true)
        ])
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.shownIDs == [id("a"), id("b")])
        #expect(await model.loadOlderMessages(through: key("q")))
        #expect(model.shownIDs == [id("q"), id("a"), id("b")])
    }

    // MARK: Stopping and letting go

    @Test("Stopping while a page is read drops it, and the model opens again as new")
    func stopDuringAPage() async {
        let service = ScriptedConversationService(messages: history(6))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadPage)
        let reading = Task { await model.loadOlderMessages() }
        #expect(await eventually { await service.heldCount(.loadPage) == 1 })
        model.stop()
        #expect(!model.isLoadingOlderMessages)
        await service.release(.loadPage)
        await reading.value
        #expect(model.phase == .idle)
        #expect(model.timeline.isEmpty)
        await model.start()
        #expect(model.shownIDs == [id("m4"), id("m5")])
        await model.loadOlderMessages()
        #expect(model.shownIDs.count == 4)
    }

    @Test("Stopping while a new reply's quote is looked up drops what the lookup finds")
    func stopDuringAQuoteLookup() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [older] + history(3))
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.hold(.loadMessages)
        await service.deliver(incoming("Re", id: "r", at: 10, inReplyTo: id("older")))
        #expect(await eventually { await service.heldCount(.loadMessages) == 1 })
        model.stop()
        await service.release(.loadMessages)
        await settle()
        #expect(model.timeline.isEmpty)
        await model.start()
        let quote = QuoteSummary(older, author: TestPeople().author(older.key.author))
        #expect(model.item("r")?.quote == quote)
    }

    @Test("Stopping while a read mark is on its way lets the next opening mark at once")
    func stopDuringAReadMark() async {
        let unread = (1...2).map { incoming("\($0)", id: "\($0)", at: Double($0)) }
        let service = ScriptedConversationService(messages: unread)
        let model = makeModel(service)
        await model.start()
        await service.hold(.markRead)
        let marking = Task { await model.markRead(through: key("1")) }
        #expect(await eventually { await service.heldCount(.markRead) == 1 })
        model.stop()
        await service.release(.markRead)
        await marking.value
        await model.start()
        await model.markRead(through: key("2"))
        let marks = await service.calls.filter { if case .markRead = $0 { true } else { false } }
        #expect(marks == [.markRead(through: key("1")), .markRead(through: key("2"))])
    }

    @Test("A model let go stops following its conversation")
    func releasedModelStopsFollowing() async {
        let service = ScriptedConversationService(messages: history(2))
        var model: ConversationModel? = makeModel(service)
        await model?.start()
        #expect(await service.openStreamCount == 1)
        weak let released = model
        model = nil
        #expect(released == nil)
        #expect(await eventually { await service.openStreamCount == 0 })
    }
}
