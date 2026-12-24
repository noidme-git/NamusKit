import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import Testing

/// A request, a conversation someone the person doesn't know started, takes no messages until it's accepted, unless
/// the policy allows answering requests, and the composer says whether it can send.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelRequestTests {
    @Test("Nothing is sent in a request, before the person accepts it, and a failure says why")
    func requestRefusesSending() async {
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = makeModel(service)
        await model.start()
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
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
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
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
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
}
