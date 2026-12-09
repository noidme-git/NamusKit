import Foundation
import NamusKitChatUI
import NamusKitMessaging
import NamusKitUI
import NamusKitTesting
import SwiftUI
import Testing

/// The composer sends its draft, replies with a quote, edits the person's own messages, and gives everything back
/// when sending fails.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelComposerTests {
    /// An open model over `service`.
    func openModel(_ service: ScriptedConversationService) async -> ConversationModel {
        let model = makeModel(service)
        await model.start()
        return model
    }

    // MARK: Sending

    @Test("Sending sends the draft trimmed, empties the composer, and shows the message from the stream")
    func sendsTheDraft() async {
        let service = ScriptedConversationService()
        let model = await openModel(service)
        model.draft = "  On my way\n "
        await model.send()
        #expect(model.draft.isEmpty)
        #expect(await service.calls.contains(.send(text: "On my way", attachmentCount: 0, inReplyTo: nil)))
        #expect(await eventually { model.timeline.messageItems.first?.text == "On my way" })
        #expect(model.timeline.messageItems.first?.status == .pending)
    }

    @Test("An empty draft sends nothing", arguments: ["", "   ", "\n\t"])
    func emptyDraft(draft: String) async {
        let service = ScriptedConversationService()
        let model = await openModel(service)
        model.draft = draft
        await model.send()
        #expect(await service.calls.allSatisfy { if case .send = $0 { false } else { true } })
        #expect(model.failure == nil)
    }

    @Test("A draft that can't be sent comes back, with its reply, and a failure says why")
    func failedSend() async {
        let service = ScriptedConversationService(messages: [incoming("Question", id: "q", at: 999, isRead: true)])
        let model = await openModel(service)
        await service.fail(.send, with: MessagingError.tooLarge)
        model.startReply(to: id("q"))
        model.draft = "Answer"
        await model.send()
        #expect(model.draft == "Answer")
        #expect(model.composerMode.messageID == id("q"))
        #expect(model.failure?.operation == .send)
        #expect(model.failure?.error as? MessagingError == .tooLarge)
    }

    @Test("A draft that can't be sent doesn't overwrite what the person typed since")
    func failedSendKeepsNewTyping() async {
        let service = ScriptedConversationService()
        let model = await openModel(service)
        await service.hold(.send)
        await service.fail(.send, with: ScriptedError())
        model.draft = "First"
        let sending = Task { await model.send() }
        #expect(await eventually { await service.heldCount(.send) == 1 })
        model.draft = "Second"
        await service.release(.send)
        await sending.value
        #expect(model.draft == "Second")
        #expect(model.failure?.operation == .send)
    }

    @Test("Files go with a caption, as a reply when replying, and leave the draft as it is")
    func sendsAttachments() async {
        let question = incoming("Send the photo?", id: "q", at: 999, isRead: true)
        let service = ScriptedConversationService(messages: [question])
        let model = await openModel(service)
        model.draft = "Still typing"
        model.startReply(to: id("q"))
        let photo = Attachment(reference: "p", contentType: "image/jpeg")
        await model.send([photo], caption: " Here ")
        #expect(await service.calls.contains(.send(text: "Here", attachmentCount: 1, inReplyTo: id("q"))))
        #expect(model.draft == "Still typing")
        #expect(model.composerMode == .newMessage)
    }

    @Test("Nothing is sent in a request, before the person accepts it, and a failure says why")
    func requestRefusesSending() async {
        let request = Conversation(with: asha.publicIdentity, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = await openModel(service)
        #expect(!model.canSend)
        model.draft = "Hello?"
        await model.send()
        #expect(model.draft == "Hello?")
        #expect(await service.calls.allSatisfy { if case .send = $0 { false } else { true } })
        #expect(model.failure?.operation == .send)
        #expect(model.failure?.error as? ConversationError == .requestNotAccepted)
    }

    @Test("A policy that allows answering requests sends in one")
    func requestAnswered() async {
        let request = Conversation(with: asha.publicIdentity, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = makeModel(service, actionPolicy: MessageActionPolicy(allowsAnsweringRequests: true))
        await model.start()
        #expect(model.canSend)
        model.draft = "Hello"
        await model.send()
        #expect(await service.calls.contains(.send(text: "Hello", attachmentCount: 0, inReplyTo: nil)))
    }

    @Test("The composer can send once the conversation is open, and once a request is accepted")
    func canSend() async {
        let request = Conversation(with: asha.publicIdentity, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = makeModel(service)
        #expect(!model.canSend)
        await model.start()
        #expect(!model.canSend)
        await service.save(chat)
        #expect(await eventually { model.canSend })
        model.stop()
        #expect(!model.canSend)
    }

    @Test("Nothing is sent before the model opens")
    func notOpen() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        model.draft = "Early"
        await model.send()
        #expect(model.draft == "Early")
        #expect(await service.calls.isEmpty)
    }

    @Test("Sending takes the unread line away")
    func sendingClearsTheUnreadLine() async {
        let service = ScriptedConversationService(messages: [incoming("New", id: "n", at: 1)])
        let model = await openModel(service)
        #expect(model.timeline.contains { $0.id == .unreadDivider })
        model.draft = "Reply"
        await model.send()
        #expect(!model.timeline.contains { $0.id == .unreadDivider })
    }

    // MARK: Replying

    @Test("A reply quotes its message, goes with it, and ends once sent")
    func reply() async {
        let question = incoming("Dinner?", id: "q", at: 999, isRead: true)
        let service = ScriptedConversationService(messages: [question])
        let model = await openModel(service)
        model.startReply(to: id("q"))
        #expect(model.composerMode == .reply(id("q"), quote: QuoteSummary(question, author: asha.author)))
        model.draft = "Yes"
        await model.send()
        #expect(model.composerMode == .newMessage)
        #expect(await service.calls.contains(.send(text: "Yes", attachmentCount: 0, inReplyTo: id("q"))))
    }

    @Test("A reply can be cancelled, keeping the draft")
    func cancelReply() async {
        let service = ScriptedConversationService(messages: [incoming("Dinner?", id: "q", at: 999, isRead: true)])
        let model = await openModel(service)
        model.startReply(to: id("q"))
        model.draft = "Maybe"
        model.cancelReplyOrEdit()
        #expect(model.composerMode == .newMessage)
        #expect(model.draft == "Maybe")
    }

    @Test("A deleted message, or one not shown, can't be replied to")
    func replyRefused() async {
        let service = ScriptedConversationService(messages: [incoming("", id: "gone", at: 999, isDeleted: true)])
        let model = await openModel(service)
        model.startReply(to: id("gone"))
        model.startReply(to: id("nowhere"))
        #expect(model.composerMode == .newMessage)
        #expect(model.failure == nil)
    }

    // MARK: Editing

    @Test("Editing puts the message's words in the composer, and saving sends the new words")
    func edit() async {
        let mine = outgoing("Typo", id: "a", at: 950)
        let service = ScriptedConversationService(messages: [mine])
        let model = await openModel(service)
        model.draft = "Half a thought"
        model.startEditing(id("a"))
        #expect(model.draft == "Typo")
        #expect(model.composerMode == .edit(id("a"), quote: QuoteSummary(mine, author: you.author)))
        model.draft = "Fixed "
        await model.send()
        #expect(await service.calls.contains(.edit(id("a"), text: "Fixed")))
        #expect(model.composerMode == .newMessage)
        #expect(model.draft == "Half a thought")
        #expect(await eventually { model.item("a")?.text == "Fixed" && model.item("a")?.isEdited == true })
    }

    @Test("Saving unchanged words ends the edit without sending")
    func unchangedEdit() async {
        let service = ScriptedConversationService(messages: [outgoing("Same", id: "a", at: 950)])
        let model = await openModel(service)
        model.startEditing(id("a"))
        await model.send()
        #expect(model.composerMode == .newMessage)
        #expect(await service.calls.allSatisfy { if case .edit = $0 { false } else { true } })
    }

    @Test("Empty new words aren't saved, and the edit goes on")
    func emptyEdit() async {
        let service = ScriptedConversationService(messages: [outgoing("Words", id: "a", at: 950)])
        let model = await openModel(service)
        model.startEditing(id("a"))
        model.draft = "  "
        await model.send()
        #expect(model.composerMode.messageID == id("a"))
        #expect(await service.calls.allSatisfy { if case .edit = $0 { false } else { true } })
    }

    @Test("Cancelling an edit gives back the draft from before it")
    func cancelEdit() async {
        let service = ScriptedConversationService(messages: [outgoing("Words", id: "a", at: 950)])
        let model = await openModel(service)
        model.draft = "Before"
        model.startEditing(id("a"))
        model.cancelReplyOrEdit()
        #expect(model.draft == "Before")
        #expect(model.composerMode == .newMessage)
    }

    @Test("Moving from one edit to another, or to a reply, keeps the draft from before the first")
    func editThenEditThenReply() async {
        let service = ScriptedConversationService(messages: [
            outgoing("One", id: "a", at: 950),
            outgoing("Two", id: "b", at: 960),
            incoming("Three", id: "c", at: 970, isRead: true)
        ])
        let model = await openModel(service)
        model.draft = "Before"
        model.startEditing(id("a"))
        model.startEditing(id("b"))
        #expect(model.draft == "Two")
        model.startReply(to: id("c"))
        #expect(model.draft == "Before")
        #expect(model.composerMode.messageID == id("c"))
    }

    @Test("Someone else's message, or one past its edit window, can't be edited")
    func editRefused() async {
        let service = ScriptedConversationService(messages: [
            incoming("Theirs", id: "theirs", at: 950, isRead: true),
            outgoing("Old", id: "old", at: 0)
        ])
        let model = await openModel(service)
        model.startEditing(id("theirs"))
        model.startEditing(id("old"))
        #expect(model.composerMode == .newMessage)
        #expect(model.draft.isEmpty)
    }

    @Test("An edit window that closes while editing leaves a failure, and keeps the new words, still editing")
    func editWindowCloses() async {
        let clock = ManualClock(startDate: at(950))
        let service = ScriptedConversationService(messages: [outgoing("Words", id: "a", at: 900)])
        let model = makeModel(service, clock: clock, now: { clock.date })
        await model.start()
        model.draft = "Before"
        model.startEditing(id("a"))
        model.draft = "Too late"
        clock.adjustDate(by: .seconds(15 * 60 + 1 - 50))
        await model.send()
        #expect(model.failure?.operation == .edit)
        #expect(model.failure?.error as? ConversationError == .notAllowed(.edit))
        #expect(model.composerMode.messageID == id("a"))
        #expect(model.draft == "Too late")
        #expect(await service.calls.allSatisfy { if case .edit = $0 { false } else { true } })
        model.cancelReplyOrEdit()
        #expect(model.draft == "Before")
        #expect(model.composerMode == .newMessage)
    }

    @Test("An edit that can't be saved comes back to the composer, with a failure")
    func failedEdit() async {
        let service = ScriptedConversationService(messages: [outgoing("Words", id: "a", at: 950)])
        let model = await openModel(service)
        await service.fail(.edit, with: ScriptedError())
        model.draft = "Before"
        model.startEditing(id("a"))
        model.draft = "New words"
        await model.send()
        #expect(model.failure?.operation == .edit)
        #expect(model.composerMode.messageID == id("a"))
        #expect(model.draft == "New words")
        model.cancelReplyOrEdit()
        #expect(model.draft == "Before")
    }

    @Test("Cancelling with nothing to cancel changes nothing")
    func cancelNothing() async {
        let model = await openModel(ScriptedConversationService())
        model.draft = "Typing"
        model.cancelReplyOrEdit()
        #expect(model.draft == "Typing")
        #expect(model.composerMode == .newMessage)
    }
}
