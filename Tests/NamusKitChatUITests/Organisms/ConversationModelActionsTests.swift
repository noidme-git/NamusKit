import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import NamusKitUI
import Testing

/// Reacting, sending again, deleting and removing go through the service as each message allows, and what isn't allowed
/// leaves a failure that says which action was turned down.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelActionsTests {
    /// An open model over `messages`, and its service.
    func open(_ messages: [MessageRecord]) async -> (ConversationModel, ScriptedConversationService) {
        let service = ScriptedConversationService(messages: messages)
        let model = makeModel(service)
        await model.start()
        return (model, service)
    }

    // MARK: Actions allowed

    @Test("A message's actions come from the policy, at the model's time")
    func actions() async {
        let (model, _) = await open([
            outgoing("Mine", id: "a", at: 950, status: .delivered),
            incoming("Theirs", id: "b", at: 960, isRead: true)
        ])
        let own: [MessageAction] = [.reply, .react, .copy, .forward, .edit, .info, .delete, .remove]
        #expect(model.actions(for: key("a", from: you)) == own)
        #expect(model.actions(for: key("b")) == [.reply, .react, .copy, .forward, .remove])
        #expect(model.actions(for: key("nowhere")).isEmpty)
    }

    @Test("A message offers no actions before the model opens")
    func noActionsBeforeOpening() {
        #expect(makeModel(ScriptedConversationService()).actions(for: key("a")).isEmpty)
    }

    // MARK: Reactions

    @Test("Reacting sets the person's reaction, and shows it from the stream")
    func react() async {
        let (model, service) = await open([incoming("Hi", id: "a", at: 1, isRead: true)])
        await model.react(to: key("a"), with: "👍")
        #expect(await service.calls.contains(.react(key("a"), emoji: "👍")))
        let yours = ReactionSummary(.emoji("👍"), count: 1, includesYou: true)
        #expect(await eventually { model.item("a")?.reactions == [yours] })
    }

    @Test("Reacting with the emoji the person gave already takes it back")
    func reactAgainTakesBack() async {
        let (model, service) = await open([
            incoming("Hi", id: "a", at: 1, isRead: true, reactions: [reaction("👍", by: you)])
        ])
        await model.react(to: key("a"), with: "👍")
        #expect(await service.calls.contains(.react(key("a"), emoji: nil)))
    }

    @Test("Another emoji replaces the person's reaction; nil takes it back")
    func reactionChanges() async {
        let (model, service) = await open([
            incoming("Hi", id: "a", at: 1, isRead: true, reactions: [reaction("👍", by: you)])
        ])
        await model.react(to: key("a"), with: "❤️")
        #expect(await service.calls.last == .react(key("a"), emoji: "❤️"))
        #expect(await eventually { model.item("a")?.reactions.first?.id == "❤️" })
        await model.react(to: key("a"), with: nil)
        #expect(await service.calls.last == .react(key("a"), emoji: nil))
    }

    @Test("Taking back a reaction the person never gave sends nothing")
    func takeBackNothing() async {
        let (model, service) = await open([
            incoming("Hi", id: "a", at: 1, isRead: true, reactions: [reaction("👍", by: asha)])
        ])
        await model.react(to: key("a"), with: nil)
        #expect(await service.calls.allSatisfy { if case .react = $0 { false } else { true } })
        #expect(model.failure == nil)
    }

    @Test("A failed message can't be reacted to, and says so")
    func reactRefused() async {
        let (model, service) = await open([outgoing("Lost", id: "a", at: 1, status: .failed)])
        await model.react(to: key("a", from: you), with: "👍")
        #expect(model.failure?.operation == .react)
        #expect(model.failure?.error as? ConversationError == .notAllowed(.react))
        #expect(await service.calls.allSatisfy { if case .react = $0 { false } else { true } })
    }

    @Test("A reaction that can't be sent leaves a failure")
    func reactFails() async {
        let (model, service) = await open([incoming("Hi", id: "a", at: 1, isRead: true)])
        await service.fail(.react, with: ScriptedError())
        await model.react(to: key("a"), with: "👍")
        #expect(model.failure?.operation == .react)
        #expect(model.failure?.error as? ScriptedError == ScriptedError())
    }

    @Test("A message no longer shown can't be acted on, and says so")
    func notShown() async {
        let (model, _) = await open([])
        await model.react(to: key("gone"), with: "👍")
        #expect(model.failure?.operation == .react)
        #expect(model.failure?.error as? ConversationError == .messageNotShown)
    }

    // MARK: Resend, delete, remove

    @Test("A failed message is sent again")
    func resend() async {
        let (model, service) = await open([outgoing("Lost", id: "a", at: 1, status: .failed)])
        #expect(model.item("a")?.status == .failed)
        await model.resend(key("a", from: you))
        #expect(await service.calls.contains(.resend(key("a", from: you))))
        #expect(await eventually { model.item("a")?.status == .pending })
    }

    @Test("A message that didn't fail isn't sent again")
    func resendRefused() async {
        let (model, service) = await open([outgoing("Fine", id: "a", at: 1, status: .delivered)])
        await model.resend(key("a", from: you))
        #expect(await service.calls.allSatisfy { if case .resend = $0 { false } else { true } })
        #expect(model.failure?.operation == .resend)
        #expect(model.failure?.error as? ConversationError == .notAllowed(.resend))
    }

    @Test("Sending again that fails leaves a failure")
    func resendFails() async {
        let (model, service) = await open([outgoing("Lost", id: "a", at: 1, status: .failed)])
        await service.fail(.resend, with: ScriptedError())
        await model.resend(key("a", from: you))
        #expect(model.failure?.operation == .resend)
    }

    @Test("Deleting the person's message for everyone leaves its placeholder")
    func delete() async {
        let (model, service) = await open([outgoing("Oops", id: "a", at: 1, reactions: [reaction("😂", by: asha)])])
        await model.delete(key("a", from: you))
        #expect(await service.calls.contains(.delete(key("a", from: you))))
        #expect(await eventually { model.item("a")?.isDeleted == true })
        #expect(model.item("a")?.text.isEmpty == true)
        #expect(model.item("a")?.reactions.isEmpty == true)
        #expect(model.actions(for: key("a", from: you)) == [.remove])
    }

    @Test("Someone else's message can't be deleted for everyone")
    func deleteRefused() async {
        let (model, service) = await open([incoming("Theirs", id: "a", at: 1, isRead: true)])
        await model.delete(key("a"))
        #expect(model.failure?.operation == .delete)
        #expect(model.failure?.error as? ConversationError == .notAllowed(.delete))
        #expect(await service.calls.allSatisfy { if case .delete = $0 { false } else { true } })
    }

    @Test("A deletion window that closed refuses the deletion")
    func deletionWindow() async {
        let service = ScriptedConversationService(messages: [outgoing("Old", id: "a", at: 0)])
        let model = makeModel(service, actionPolicy: MessageActionPolicy(deletionWindow: .seconds(60)))
        await model.start()
        await model.delete(key("a", from: you))
        #expect(model.failure?.operation == .delete)
    }

    @Test("A deletion that fails leaves a failure")
    func deleteFails() async {
        let (model, service) = await open([outgoing("Oops", id: "a", at: 1)])
        await service.fail(.delete, with: ScriptedError())
        await model.delete(key("a", from: you))
        #expect(model.failure?.operation == .delete)
    }

    @Test("Removing a message takes it off this device and out of the timeline")
    func remove() async {
        let (model, service) = await open([
            incoming("Theirs", id: "a", at: 1, isRead: true),
            incoming("Next", id: "b", at: 2, isRead: true)
        ])
        await model.remove(key("a"))
        #expect(await service.calls.contains(.removeMessage(key("a"))))
        #expect(await eventually { model.shownIDs == [id("b")] })
    }

    @Test("A deleted message can still be removed")
    func removeDeleted() async {
        let (model, service) = await open([incoming("", id: "a", at: 1, isDeleted: true)])
        await model.remove(key("a"))
        #expect(await service.calls.contains(.removeMessage(key("a"))))
    }

    @Test("A removal that fails leaves a failure")
    func removeFails() async {
        let (model, service) = await open([incoming("Theirs", id: "a", at: 1, isRead: true)])
        await service.fail(.removeMessage, with: ScriptedError())
        await model.remove(key("a"))
        #expect(model.failure?.operation == .remove)
    }

    // MARK: Parts

    @Test("A part goes with its fallback words, as a reply when replying, leaving the draft; blank words send nothing")
    func sendsAPartWithItsFallback() async {
        let (model, service) = await open([incoming("How much?", id: "q", at: 999, isRead: true)])
        model.draft = "Still typing"
        model.startReply(to: key("q"))
        await model.send(sharedItem, text: " Item 5\n")
        let sent = ScriptedConversationService.Call.send(
            text: "Item 5",
            attachmentCount: 0,
            inReplyTo: id("q"),
            part: sharedItem
        )
        #expect(await service.calls.contains(sent))
        #expect(model.draft == "Still typing")
        #expect(model.composerMode == .newMessage)
        #expect(await eventually { model.timeline.messageItems.last?.part == sharedItem })
        await model.send(sharedItem, text: " \n")
        #expect(await service.calls.count(where: { if case .send = $0 { true } else { false } }) == 1)
    }

    // MARK: Failures

    @Test("Each failure is new, and dismissing it forgets it")
    func failures() async {
        let (model, service) = await open([incoming("Hi", id: "a", at: 1, isRead: true)])
        await service.fail(.react, with: ScriptedError())
        await model.react(to: key("a"), with: "👍")
        let first = model.failure
        await service.fail(.react, with: ScriptedError())
        await model.react(to: key("a"), with: "👍")
        #expect(model.failure != first)
        #expect(model.failure?.id != first?.id)
        model.dismissFailure()
        #expect(model.failure == nil)
        model.dismissFailure()
        #expect(model.failure == nil)
    }

    @Test("Nothing is acted on before the model opens")
    func notOpen() async {
        let service = ScriptedConversationService(messages: [incoming("Hi", id: "a", at: 1)])
        let model = makeModel(service)
        await model.react(to: key("a"), with: "👍")
        await model.resend(key("a"))
        await model.delete(key("a"))
        await model.remove(key("a"))
        #expect(await service.calls.isEmpty)
        #expect(model.failure == nil)
    }
}
