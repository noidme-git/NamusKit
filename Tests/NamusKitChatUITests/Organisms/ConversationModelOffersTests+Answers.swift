import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI
import Testing

// MARK: - Answers on their way, and what the actions hand back

extension ConversationModelOffersTests {
    @Test("An answer on its way to the service holds the offer: its card offers no answer, and a second isn't sent")
    func secondAnswerWhileSending() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        await service.hold(.send)
        let first = Task { await model.respond(to: firstOffer, with: .accept) }
        #expect(await eventually { await service.heldCount(.send) == 1 })
        #expect(model.item("make")?.offer?.responses == [])
        let second = Task { await model.respond(to: firstOffer, with: .decline) }
        #expect(await eventually {
            let heldSends = await service.heldCount(.send)
            return model.failure != nil || heldSends == 2
        })
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.decline))
        await service.release(.send)
        #expect(await first.value == nil)
        #expect(await second.value?.error as? ConversationError == .offerNotAllowed(.decline))
        #expect(await sentSteps(service).map(\.0.step) == [.accept])
        #expect(await eventually { model.item("make")?.offer?.state == .accepted })
    }

    @Test("A sent answer holds the offer until the service's change shows it, so a second tap sends nothing")
    func secondAnswerBeforeItShows() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        await service.holdSendReports()
        await model.respond(to: firstOffer, with: .accept)
        #expect(model.item("make")?.offer?.responses == [])
        await model.respond(to: firstOffer, with: .accept)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.accept))
        #expect(await sentSteps(service).map(\.0.step) == [.accept])
        await service.releaseSendReports()
        #expect(await eventually { model.item("make")?.offer?.state == .accepted })
    }

    @Test("An answer that fails to send gives the card its answers back")
    func failedAnswerReopens() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        await service.fail(.send, with: ScriptedError())
        await model.respond(to: firstOffer, with: .accept)
        #expect(model.failure?.error is ScriptedError)
        #expect(model.item("make")?.offer?.responses == [.accept, .counter, .decline])
        await model.respond(to: firstOffer, with: .accept)
        #expect(await sentSteps(service).map(\.0.step) == [.accept, .accept])
    }

    @Test("An answer goes as no reply, and the reply the person started stays in the composer")
    func answerIsNoReply() async throws {
        let service = ScriptedConversationService(messages: [
            offerStep(.make, 500, by: asha, id: "make", at: 10),
            incoming("Still there?", id: "question", at: 20)
        ])
        let model = makeModel(service)
        await model.start()
        let question = try #require(model.item("question")?.id)
        model.startReply(to: question)
        await model.respond(to: firstOffer, with: .accept)
        var replyTargets: [MessageRecord.ID?] = []
        for case .send(_, _, let inReplyTo, _, _?) in await service.calls {
            replyTargets.append(inReplyTo)
        }
        #expect(replyTargets == [nil])
        #expect(model.composerMode.messageKey == question)
    }

    @Test("Each offer action hands back the failure it leaves, and nil once the service kept the step")
    func actionsHandBackTheirFailure() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        #expect(await model.respond(to: firstOffer, with: .decline)?.error as? ConversationError == .notOpen)
        await model.start()
        let refused = await model.respond(to: firstOffer, with: .counter)
        #expect(refused?.error as? ConversationError == .invalidOffer)
        #expect(refused == model.failure)
        await service.fail(.send, with: ScriptedError())
        #expect(await model.respond(to: firstOffer, with: .counter, amount: 450)?.error is ScriptedError)
        #expect(await model.respond(to: firstOffer, with: .counter, amount: 450) == nil)
        let late = await model.respond(to: firstOffer, with: .accept)
        #expect(late?.error as? ConversationError == .offerNotAllowed(.accept))
        #expect(await model.makeOffer(amount: 0, currencyCode: "INR")?.error as? ConversationError == .invalidOffer)
        #expect(await model.makeOffer(amount: 5, currencyCode: "INR") == nil)
    }

    @Test("A counter may lapse, on the injected clock while it shows; an expiry on an ending step isn't sent")
    func counterLapses() async {
        let clock = ManualClock()
        let service = ScriptedConversationService(
            messages: [offerStep(.make, 500, by: asha, id: "make", at: 0)],
            now: { clock.date }
        )
        let model = makeModel(service, clock: clock, now: { clock.date })
        await model.start()
        let refused = await model.respond(to: firstOffer, with: .accept, expirationDate: at(60))
        #expect(refused?.error as? ConversationError == .invalidOffer)
        #expect(await sentSteps(service).isEmpty)
        #expect(await model.respond(to: firstOffer, with: .counter, amount: 450, expirationDate: at(60)) == nil)
        #expect(await sentSteps(service).first?.0.expirationDate == at(60))
        #expect(await eventually { model.timeline.messageItems.last?.offer?.responses == [.withdraw] })
        clock.advance(by: .seconds(60))
        #expect(await eventually { model.timeline.messageItems.last?.offer?.state == .expired })
        #expect(model.item("make")?.offer?.state == .countered)
    }
}
