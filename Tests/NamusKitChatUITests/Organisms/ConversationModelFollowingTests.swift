import Foundation
import NamusKitChatUI
import NamusKitUI
import SwiftUI
import Testing

/// While open, the model shows what the service's stream reports: new messages in their place, changes, removals,
/// and the conversation itself.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelFollowingTests {
    @Test("A new message shows in its place by date")
    func newMessage() async {
        let service = ScriptedConversationService(messages: [
            incoming("One", id: "1", at: 10, isRead: true),
            incoming("Three", id: "3", at: 30, isRead: true)
        ])
        let model = makeModel(service)
        await model.start()
        await service.deliver(incoming("Two", id: "2", at: 20))
        #expect(await eventually { model.shownIDs == [id("1"), id("2"), id("3")] })
        await service.deliver(incoming("Four", id: "4", at: 40))
        #expect(await eventually { model.shownIDs.last == id("4") })
    }

    @Test("A message sent at the same moment as one shown goes after it")
    func sameMoment() async {
        let service = ScriptedConversationService(messages: [incoming("First", id: "1", at: 10, isRead: true)])
        let model = makeModel(service)
        await model.start()
        await service.deliver(incoming("Second", id: "2", at: 10))
        #expect(await eventually { model.shownIDs == [id("1"), id("2")] })
    }

    @Test("A change to a message shown replaces it")
    func changedMessage() async {
        let original = outgoing("Hi", id: "a", at: 10, status: .pending)
        let service = ScriptedConversationService(messages: [original])
        let model = makeModel(service)
        await model.start()
        #expect(model.item("a")?.status == .pending)
        var read = original
        read.status = .read
        await service.deliver(read)
        #expect(await eventually { model.item("a")?.status == .read })
        #expect(model.shownIDs == [id("a")])
    }

    @Test("A removed message leaves the timeline")
    func removedMessage() async {
        let service = ScriptedConversationService(messages: [
            incoming("One", id: "1", at: 1, isRead: true),
            incoming("Two", id: "2", at: 2, isRead: true)
        ])
        let model = makeModel(service)
        await model.start()
        await service.publish(.messagesRemoved([key("1")]))
        #expect(await eventually { model.shownIDs == [id("2")] })
    }

    @Test("Messages of another conversation don't show, nor does their removal hide one of this conversation's")
    func otherConversation() async {
        let service = ScriptedConversationService(messages: [incoming("Kept", id: "k", isRead: true)])
        let model = makeModel(service)
        await model.start()
        await service.publish(.messagesSaved([incoming("Smuggled", id: "y", in: team.id)]))
        await service.publish(.messagesRemoved([key("k", in: team.id)]))
        await service.deliver(incoming("Here", id: "h", at: 1))
        #expect(await eventually { model.shownIDs == [id("k"), id("h")] })
    }

    @Test("A message older than those shown waits for its page while older ones haven't been read")
    func olderThanShown() async {
        let messages = (0..<4).map { incoming("\($0)", id: "m\($0)", at: 100 + Double($0), isRead: true) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service, pageSize: 2)
        await model.start()
        #expect(model.hasOlderMessages)
        await service.deliver(incoming("Late", id: "late", at: 1))
        await service.deliver(incoming("Marker", id: "marker", at: 200))
        #expect(await eventually { model.shownIDs.last == id("marker") })
        #expect(!model.shownIDs.contains(id("late")))
    }

    @Test("A message older than every one shows at the top once the whole history is shown")
    func olderWhenAllShown() async {
        let service = ScriptedConversationService(messages: [incoming("Only", id: "only", at: 100, isRead: true)])
        let model = makeModel(service)
        await model.start()
        await service.deliver(incoming("Late", id: "late", at: 1))
        #expect(await eventually { model.shownIDs == [id("late"), id("only")] })
    }

    @Test("Another author's message with a shown message's identifier doesn't replace it")
    func sameIdentifierOtherAuthor() async {
        let service = ScriptedConversationService(messages: [
            incoming("Asha's", id: "same", from: asha, at: 1, isRead: true)
        ])
        let model = makeModel(service, conversation: chat.id)
        await model.start()
        await service.publish(.messagesSaved([incoming("Impostor", id: "same", from: ravi, at: 2)]))
        await service.deliver(incoming("Marker", id: "marker", at: 3))
        #expect(await eventually { model.shownIDs.last == id("marker") })
        #expect(model.item("same")?.text == "Asha's")
    }

    @Test("A new reply to a message beyond those shown shows its quote once it's looked up")
    func newReplyQuote() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let messages = [older] + (0..<3).map { incoming("\($0)", id: "m\($0)", at: Double($0), isRead: true) }
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service, pageSize: 2)
        await model.start()
        await service.deliver(incoming("Re", id: "r", at: 10, inReplyTo: id("older")))
        let quote = QuoteSummary(older, author: TestPeople().author(older.key.author))
        #expect(await eventually { model.item("r")?.quote == quote })
    }

    @Test("A change to a quoted message beyond those shown shows in its replies' quotes")
    func quotedMessageChanges() async {
        let older = incoming("Way back", id: "older", at: -5_000, isRead: true)
        let service = ScriptedConversationService(messages: [
            older,
            incoming("Filler", id: "f", at: 0, isRead: true),
            outgoing("Re", id: "r", at: 1, inReplyTo: id("older"))
        ])
        let model = makeModel(service, pageSize: 2)
        await model.start()
        var deleted = older
        deleted.isDeleted = true
        deleted.body = MessageRecord.Body(text: "")
        await service.publish(.messagesSaved([deleted]))
        #expect(await eventually {
            model.item("r")?.quote?.content == .available(kind: .deleted, excerpt: nil, thumbnail: nil)
        })
    }

    @Test("A saved conversation shows, as when it stops being a request")
    func conversationSaved() async {
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = makeModel(service)
        await model.start()
        #expect(model.conversation?.isRequest == true)
        await service.save(chat)
        #expect(await eventually { model.conversation?.isRequest == false })
    }

    @Test("A conversation removed while it shows leaves the model missing and empty, its reply and typing gone")
    func conversationRemoved() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", isRead: true)])
        let model = makeModel(service)
        await model.start()
        model.updateComposing(.text, by: asha.id)
        model.startReply(to: key("a"))
        await service.publish(.conversationRemoved)
        #expect(await eventually { model.phase == .missing })
        #expect(model.timeline.isEmpty)
        #expect(model.conversation == nil)
        #expect(model.composingAuthors.isEmpty)
        #expect(model.composerMode == .newMessage)
    }

    @Test("Removing the message being replied to ends the reply")
    func replyTargetRemoved() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", at: 999, isRead: true)])
        let model = makeModel(service)
        await model.start()
        model.startReply(to: key("a"))
        #expect(model.composerMode.messageKey == key("a"))
        await service.publish(.messagesRemoved([key("a")]))
        #expect(await eventually { model.composerMode == .newMessage })
    }

    @Test("Deleting the message being edited ends the edit and gives back the draft")
    func editTargetDeleted() async {
        let mine = outgoing("Typo", id: "a", at: 999)
        let service = ScriptedConversationService(messages: [mine])
        let model = makeModel(service)
        await model.start()
        model.draft = "Something else"
        model.startEditing(key("a", from: you))
        #expect(model.draft == "Typo")
        var deleted = mine
        deleted.isDeleted = true
        deleted.body = MessageRecord.Body(text: "")
        await service.deliver(deleted)
        #expect(await eventually { model.composerMode == .newMessage })
        #expect(model.draft == "Something else")
    }

    @Test("An edit to the message being replied to shows in the composer's quote")
    func replyQuoteFollows() async {
        let original = incoming("Before", id: "a", at: 999, isRead: true)
        let service = ScriptedConversationService(messages: [original])
        let model = makeModel(service)
        await model.start()
        model.startReply(to: key("a"))
        var edited = original
        edited.body.text = "After"
        edited.isEdited = true
        await service.deliver(edited)
        #expect(await eventually {
            model.composerMode.quote?.content
                == .available(kind: .text, excerpt: Text(verbatim: "After"), thumbnail: nil)
        })
    }
}
