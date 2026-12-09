import Foundation
import NamusKitChatUI
import NamusKitMessaging
import NamusKitUI
import Testing

/// Opening reads the latest page with the unread messages, places the unread line, looks up quotes, and follows
/// changes; stopping lets go.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelOpeningTests {
    @Test("Opening shows the latest page, oldest first, and says whether there's more")
    func opensAtTheLatestPage() async {
        let messages = (0..<5).map { incoming("Message \($0)", id: "m\($0)", at: Double($0), isRead: true) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service, pageSize: 3)
        #expect(model.phase == .idle)
        await model.start()
        #expect(model.phase == .ready)
        #expect(model.conversation == chat)
        #expect(model.shownIDs == [id("m2"), id("m3"), id("m4")])
        #expect(model.hasOlderMessages)
        #expect(await service.calls.contains(.loadPage(before: nil, limit: 3)))
    }

    @Test("A conversation shorter than a page has no older messages")
    func shortConversation() async {
        let service = ScriptedConversationService(messages: [incoming("Only", id: "a", isRead: true)])
        let model = makeModel(service, pageSize: 3)
        await model.start()
        #expect(model.shownIDs == [id("a")])
        #expect(!model.hasOlderMessages)
    }

    @Test("An empty conversation opens with an empty timeline")
    func emptyConversation() async {
        let model = makeModel(ScriptedConversationService())
        await model.start()
        #expect(model.phase == .ready)
        #expect(model.timeline.isEmpty)
        #expect(!model.hasOlderMessages)
    }

    @Test("The first page holds the unread messages too, and the line goes above the first")
    func opensWithTheUnread() async {
        var messages = (0..<4).map { incoming("Old \($0)", id: "old\($0)", at: Double($0), isRead: true) }
        messages += (0..<5).map { incoming("New \($0)", id: "new\($0)", at: 10 + Double($0)) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(await service.calls.contains(.loadPage(before: nil, limit: 7)))
        #expect(model.timeline.contains(.unreadDivider(count: 5)))
        let divider = model.timeline.firstIndex { $0.id == .unreadDivider }
        let firstNew = model.timeline.firstIndex { $0.id == .message(id("new0")) }
        #expect(divider.map { $0 + 1 } == firstNew)
    }

    @Test("The unread read at opening stop at 450 beyond the page")
    func unreadAtOpeningAreBounded() async {
        let messages = (0..<600).map { incoming("New \($0)", id: "n\($0)", at: Double($0)) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service, pageSize: 50)
        await model.start()
        #expect(await service.calls.contains(.loadPage(before: nil, limit: 500)))
        #expect(model.shownIDs.count == 500)
        #expect(model.timeline.contains(.unreadDivider(count: 600)))
        #expect(model.hasOlderMessages)
    }

    @Test("Nothing unread places no line")
    func noUnreadNoLine() async {
        let model = makeModel(ScriptedConversationService(messages: [incoming("Read", isRead: true), outgoing("Mine")]))
        await model.start()
        #expect(!model.timeline.contains { $0.id == .unreadDivider })
    }

    @Test("A conversation that isn't there leaves the model missing")
    func missingConversation() async {
        let model = makeModel(ScriptedConversationService(conversation: nil))
        await model.start()
        #expect(model.phase == .missing)
        #expect(model.conversation == nil)
        #expect(model.failure == nil)
    }

    @Test("A failed read leaves a failure, and starting again tries again")
    func failedOpening() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", isRead: true)])
        await service.fail(.loadPage, with: ScriptedError())
        let model = makeModel(service)
        await model.start()
        #expect(model.phase == .failed)
        #expect(model.failure?.operation == .load)
        #expect(model.failure?.error is ScriptedError)
        await model.start()
        #expect(model.phase == .ready)
        #expect(model.shownIDs == [id("a")])
    }

    @Test("Starting while open does nothing")
    func startTwice() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        await model.start()
        #expect(await service.calls.filter { $0 == .loadConversation }.count == 1)
    }

    @Test("Replies on the first page show their quotes from the start, looked up once")
    func quotesLookedUpBeforeShowing() async {
        let older = incoming("Way back", id: "older", at: -10_000, isRead: true)
        let service = ScriptedConversationService(messages: [
            older,
            incoming("Filler", id: "f", at: 0, isRead: true),
            outgoing("Re", id: "r", at: 1, inReplyTo: id("older")),
            outgoing("Re again", id: "r2", at: 2, inReplyTo: id("older"))
        ])
        let model = makeModel(service, pageSize: 3)
        await model.start()
        let quote = QuoteSummary(older, author: TestPeople().author(of: older))
        #expect(model.item("r")?.quote == quote)
        #expect(model.item("r2")?.quote == quote)
        #expect(await service.calls.filter { $0 == .loadMessages([id("older")]) }.count == 1)
    }

    @Test("A reply quoting a message of another conversation shows it unavailable")
    func quotesFromElsewhereStayOut() async {
        let service = ScriptedConversationService(messages: [
            incoming("Secret", id: "secret", in: team.id, at: 0),
            incoming("Re", id: "r", at: 1, inReplyTo: id("secret"), isRead: true)
        ])
        let model = makeModel(service)
        await model.start()
        #expect(model.item("r")?.quote?.content == .unavailable)
    }

    @Test("A quote that can't be looked up shows unavailable, and the page still opens")
    func quoteLookupFails() async {
        let service = ScriptedConversationService(messages: [
            outgoing("Re", id: "r", at: 1, inReplyTo: id("gone"))
        ])
        await service.fail(.loadMessages, with: ScriptedError())
        let model = makeModel(service)
        await model.start()
        #expect(model.phase == .ready)
        #expect(model.item("r")?.quote?.content == .unavailable)
        #expect(model.failure == nil)
    }

    @Test("Stopping forgets what showed, keeps the draft, and stops following")
    func stop() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", isRead: true)])
        let model = makeModel(service)
        await model.start()
        model.draft = "Half written"
        model.stop()
        #expect(model.phase == .idle)
        #expect(model.timeline.isEmpty)
        #expect(model.conversation == nil)
        #expect(model.draft == "Half written")
        await service.deliver(incoming("After", id: "b", at: 5))
        await settle()
        #expect(model.timeline.isEmpty)
    }

    @Test("Stopping while opening drops what the opening read")
    func stopWhileOpening() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", isRead: true)])
        await service.hold(.loadPage)
        let model = makeModel(service)
        let opening = Task { await model.start() }
        #expect(await eventually { await service.heldCount(.loadPage) == 1 })
        model.stop()
        await service.release(.loadPage)
        await opening.value
        #expect(model.phase == .idle)
        #expect(model.timeline.isEmpty)
    }

    @Test("Stopping a model that isn't open does nothing")
    func stopWhenIdle() {
        let model = makeModel(ScriptedConversationService())
        model.stop()
        #expect(model.phase == .idle)
    }

    @Test("The people directory and the media directory show at once when set")
    func directoriesRebuild() async throws {
        let clip = Attachment(reference: "clip", contentType: "audio/mp4")
        let service = ScriptedConversationService(messages: [
            incoming("", id: "a", attachments: [clip], isRead: true, reactions: [reaction("👍", by: asha)])
        ])
        let model = makeModel(service)
        await model.start()
        #expect(model.item("a")?.kind == .voice(nil))
        model.media = TestMedia(descriptors: ["clip": try descriptor(.voiceNote, duration: .seconds(2))])
        #expect(model.item("a")?.kind == .voice(.seconds(2)))
        var people = TestPeople()
        people.names[asha.fingerprint] = "Asha K"
        model.people = AshaIsYou(base: people)
        #expect(model.item("a")?.reactions.first?.includesYou == true)
    }
}

/// A directory that counts Asha's reactions as the person viewing's.
private struct AshaIsYou: PeopleDirectory {
    var base: TestPeople

    func author(of message: Message) -> AuthorSummary {
        base.author(of: message)
    }

    func isYours(_ reaction: Reaction) -> Bool {
        reaction.author == asha.fingerprint
    }
}
