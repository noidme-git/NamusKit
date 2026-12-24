import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import NamusKitUI
import Testing

/// Messages sent at the same moment show in the order the store keeps them, once each: a page that holds a message
/// shown already out of that order moves it to its place, at the copy shown, and reads on from before it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelOrderingTests {
    /// A conversation whose "m1" and "m2" were sent at the same moment, "m1" kept first, as a store orders them.
    func tiedHistory() -> [MessageRecord] {
        [
            incoming("0", id: "m0", at: 0, isRead: true),
            incoming("1", id: "m1", at: 1, isRead: true),
            incoming("2", id: "m2", at: 1, isRead: true),
            incoming("3", id: "m3", at: 2, isRead: true)
        ]
    }

    /// "m1" from ``tiedHistory()``, edited.
    func editedTiedMessage() -> MessageRecord {
        var edited = tiedHistory()[1]
        edited.body.text = "Edited"
        edited.isEdited = true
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
            await service.publish(.messagesSaved([editedTiedMessage()]))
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

    // MARK: History and the sender's clock

    @Test("A message goes by its place in history, and its bubble shows its author's time")
    func placesByHistoryDateShowsSentDate() async {
        let service = ScriptedConversationService(messages: [
            incoming("Earlier", id: "e", at: 1, isRead: true),
            incoming("Question", id: "q", at: 10, isRead: true)
        ])
        let model = makeModel(service, pageSize: 1)
        await model.start()
        #expect(model.shownIDs == [id("q")])
        // Its author's clock runs behind: sent "at 5", the answer came after the question.
        await service.deliver(outgoing("Answer", id: "a", at: 5, inHistoryAt: 20))
        #expect(await eventually { model.shownIDs == [id("q"), id("a")] })
        #expect(model.item("a")?.date == at(5))
        await model.loadOlderMessages()
        #expect(model.shownIDs == [id("e"), id("q"), id("a")])
    }

    // MARK: Two authors, one identifier

    @Test("Two authors who use one identifier both show, each changed and removed by its own key")
    func twoAuthorsWithOneIDBothShow() async {
        let ashas = incoming("Asha's", id: "same", from: asha, in: team.id, at: 1, isRead: true)
        let service = ScriptedConversationService(conversation: team, messages: [ashas])
        let model = makeModel(service, conversation: team.id)
        await model.start()
        let ravis = incoming("Ravi's", id: "same", from: ravi, in: team.id, at: 2, isRead: true)
        await service.deliver(ravis)
        #expect(await eventually { model.shownKeys == [ashas.key, ravis.key] })
        var edited = ravis
        edited.body.text = "Ravi's, edited"
        await service.deliver(edited)
        #expect(await eventually { model.timeline.messageItems.map(\.text) == ["Asha's", "Ravi's, edited"] })
        await model.remove(ravis.key)
        #expect(await service.calls.contains(.removeMessage(ravis.key)))
        #expect(await eventually { model.shownKeys == [ashas.key] })
    }

    @Test("Replying to the second of two authors' messages with one identifier, the composer quotes that one")
    func composerFollowsItsMessagesKey() async {
        let ashas = incoming("Asha's", id: "same", from: asha, in: team.id, at: 1, isRead: true)
        let ravis = incoming("Ravi's", id: "same", from: ravi, in: team.id, at: 2, isRead: true)
        let service = ScriptedConversationService(conversation: team, messages: [ashas, ravis])
        let model = makeModel(service, conversation: team.id)
        await model.start()
        model.startReply(to: ravis.key)
        var edited = ravis
        edited.body.text = "Ravi's, edited"
        edited.isEdited = true
        await service.deliver(edited)
        let quote = QuoteSummary(edited, author: ravi.author)
        #expect(await eventually { model.composerMode == .reply(ravis.key, quote: quote) })
    }

    @Test("A page that holds two authors' messages with one identifier shows both")
    func pageWithTwoAuthorsOfOneIDShowsBoth() async {
        let messages = [
            incoming("Asha's", id: "same", from: asha, in: team.id, at: 1, isRead: true),
            incoming("Ravi's", id: "same", from: ravi, in: team.id, at: 2, isRead: true)
        ]
        let service = ScriptedConversationService(conversation: team, messages: messages)
        let model = makeModel(service, conversation: team.id)
        await model.start()
        #expect(model.shownKeys == messages.map(\.key))
    }

    @Test("A reply quotes the first in history of two authors' messages with the identifier it names")
    func replyQuotesTheFirstOfOneID() async {
        let ashas = incoming("Asha's", id: "same", from: asha, in: team.id, at: 1, isRead: true)
        let ravis = incoming("Ravi's", id: "same", from: ravi, in: team.id, at: 2, isRead: true)
        let reply = outgoing("Re", id: "r", in: team, at: 3, inReplyTo: id("same"))
        let service = ScriptedConversationService(conversation: team, messages: [ashas, ravis, reply])
        let model = makeModel(service, conversation: team.id)
        await model.start()
        #expect(model.item("r")?.inReplyTo == ashas.key)
        #expect(model.item("r")?.quote == QuoteSummary(ashas, author: asha.author))
    }

    @Test("A later message with the identifier a reply names doesn't take the quote of the message looked up for it")
    func laterMessageWithAQuotedIDLeavesTheQuote() async {
        let ashas = incoming("Asha's", id: "same", from: asha, in: team.id, at: 1, isRead: true)
        let between = incoming("Between", id: "between", from: asha, in: team.id, at: 2, isRead: true)
        let reply = outgoing("Re", id: "r", in: team, at: 3, inReplyTo: id("same"))
        let service = ScriptedConversationService(conversation: team, messages: [ashas, between, reply])
        let model = makeModel(service, conversation: team.id, pageSize: 1)
        await model.start()
        #expect(await eventually { model.item("r")?.quote == QuoteSummary(ashas, author: asha.author) })
        let ravis = incoming("Ravi's", id: "same", from: ravi, in: team.id, at: 4, isRead: true)
        await service.deliver(ravis)
        #expect(await eventually { model.shownKeys == [reply.key, ravis.key] })
        #expect(model.item("r")?.inReplyTo == ashas.key)
        #expect(model.item("r")?.quote == QuoteSummary(ashas, author: asha.author))
    }
}
