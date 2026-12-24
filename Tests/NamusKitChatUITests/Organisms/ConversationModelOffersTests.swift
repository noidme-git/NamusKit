import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI
import Testing

/// The model makes offers and answers them through the service, each step with its sentence as the words, in the
/// person's locale. It sends only the steps the offer allows now, by turn and by the app's offer policy, refuses the
/// rest with a failure that says why, and shows each make and counter as a card that keeps up with its offer, its
/// lapse included.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelOffersTests {
    /// The steps the service was asked to send, with their words, in order.
    func sentSteps(_ service: ScriptedConversationService) async -> [(MessageRecord.Offer, String)] {
        await service.calls.compactMap { call in
            guard case .send(let text, _, _, _, let offer?) = call else { return nil }
            return (offer, text)
        }
    }

    /// A locale unlike the tests' and any likely host's, which groups thousands with a full stop.
    let germanLocale = Locale(identifier: "de_DE")

    /// The sentence a step is sent with, in `locale`, the tests' by default.
    func sentence(_ step: OfferSummary.Step, _ amount: Decimal? = nil, in locale: Locale = testLocale) -> String? {
        OfferSummary.fallbackText(
            for: step,
            price: amount.map { Price(amount: $0, currencyCode: "INR") },
            locale: locale
        )
    }

    @Test("Making an offer sends its step under a new identifier, its words the sentence in the person's locale")
    func makeOffer() async throws {
        let service = ScriptedConversationService()
        let model = makeModel(service, locale: germanLocale)
        await model.start()
        let subject = try #require(ConversationRecord.Subject(rawValue: "item-9"))
        await model.makeOffer(amount: 4_500, currencyCode: "INR", subject: subject, expirationDate: at(90_000))
        let sent = try #require(await sentSteps(service).first)
        #expect(sent.0.step == .make)
        #expect(sent.0.amount == 4_500)
        #expect(sent.0.currencyCode == "INR")
        #expect(sent.0.subject == subject)
        #expect(sent.0.expirationDate == at(90_000))
        #expect(sent.1 == sentence(.make, 4_500, in: germanLocale))
        #expect(sent.1.contains("4.500"))
        #expect(!sent.1.contains("4,500"))
        #expect(model.failure == nil)
        #expect(await eventually { model.timeline.messageItems.last?.offer?.responses == [.withdraw] })
        #expect(model.timeline.messageItems.last?.offer?.isFromYou == true)
    }

    @Test("An offer that breaks a rule of steps isn't sent, and a failure says why")
    func invalidOffer() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        await model.makeOffer(amount: 0, currencyCode: "INR")
        await model.makeOffer(amount: 5, currencyCode: "rupees")
        #expect(await sentSteps(service).isEmpty)
        #expect(model.failure?.operation == .send)
        #expect(model.failure?.error as? ConversationError == .invalidOffer)
    }

    @Test("No offer is made in a request the person hasn't accepted")
    func noOfferInARequest() async {
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        let service = ScriptedConversationService(conversation: request)
        let model = makeModel(service)
        await model.start()
        await model.makeOffer(amount: 5, currencyCode: "INR")
        #expect(await sentSteps(service).isEmpty)
        #expect(model.failure?.error as? ConversationError == .requestNotAccepted)
    }

    @Test("Accepting the other side's offer sends the step with the amount it accepts, and the card says accepted")
    func accept() async throws {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        #expect(model.item("make")?.offer?.responses == [.accept, .counter, .decline])
        await model.respond(to: firstOffer, with: .accept)
        let sent = try #require(await sentSteps(service).first)
        #expect(sent.0.id == firstOffer)
        #expect(sent.0.step == .accept)
        #expect(sent.0.amount == 500)
        #expect(sent.1 == sentence(.accept, 500))
        #expect(await eventually { model.item("make")?.offer?.state == .accepted })
        #expect(model.item("make")?.offer?.responses == [])
        #expect(model.timeline.messageItems.last?.offer == nil)
        #expect(model.timeline.messageItems.last?.text == sent.1)
    }

    @Test("A counter sends the amount named and passes the turn; with no amount above zero nothing is sent")
    func counter() async throws {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        await model.respond(to: firstOffer, with: .counter)
        #expect(model.failure?.error as? ConversationError == .invalidOffer)
        model.dismissFailure()
        await model.respond(to: firstOffer, with: .counter, amount: 450)
        let sent = try #require(await sentSteps(service).first)
        #expect(sent.0.step == .counter)
        #expect(sent.0.amount == 450)
        #expect(sent.1 == sentence(.counter, 450))
        #expect(await eventually { model.item("make")?.offer?.state == .countered })
        #expect(model.timeline.messageItems.last?.offer?.responses == [.withdraw])
        #expect(model.failure == nil)
    }

    @Test("Declining and withdrawing send their sentence, which names no amount")
    func declineAndWithdraw() async throws {
        let service = ScriptedConversationService(messages: [
            offerStep(.make, 500, by: asha, offer: firstOffer, at: 10),
            offerStep(.make, 300, by: you, offer: secondOffer, at: 20)
        ])
        let model = makeModel(service)
        await model.start()
        await model.respond(to: firstOffer, with: .decline)
        await model.respond(to: secondOffer, with: .withdraw)
        let sent = await sentSteps(service)
        #expect(sent.map(\.0.step) == [.decline, .withdraw])
        #expect(sent.map(\.0.amount) == [nil, nil])
        #expect(sent.map(\.1) == [sentence(.decline), sentence(.withdraw)])
    }

    @Test("A counter that failed to send gives the card its answers back, and can't be sent again beside them")
    func failedCounterIsAnsweredFromItsCard() async throws {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        #expect(await model.respond(to: firstOffer, with: .counter, amount: 450) == nil)
        #expect(await eventually { model.item("make")?.offer?.state == .countered })
        var counter = try #require(await service.history.last { $0.body.offer?.step == .counter })
        counter.status = .failed
        await service.deliver(counter)
        #expect(await eventually { model.item("make")?.offer?.responses == [.accept, .counter, .decline] })
        await model.resend(counter.key)
        #expect(model.failure?.operation == .resend)
        #expect(model.failure?.error as? ConversationError == .notAllowed(.resend))
        await settle()
        #expect(await !service.calls.contains(.resend(counter.key)))
        #expect(model.item("make")?.offer?.responses == [.accept, .counter, .decline])
    }

    @Test("In a group, a counter that failed to reach someone still counts, and is sent again to those it missed")
    func failedCounterInAGroupIsResent() async throws {
        let service = ScriptedConversationService(
            conversation: team,
            messages: [offerStep(.make, 500, by: asha, id: "make", at: 10, in: team.id)]
        )
        let model = makeModel(service, conversation: team.id)
        await model.start()
        #expect(await model.respond(to: firstOffer, with: .counter, amount: 450) == nil)
        #expect(await eventually { model.item("make")?.offer?.state == .countered })
        var counter = try #require(await service.history.last { $0.body.offer?.step == .counter })
        counter.status = .failed
        await service.deliver(counter)
        #expect(await eventually { model.timeline.messageItems.last?.status == .failed })
        #expect(model.item("make")?.offer?.state == .countered)
        #expect(model.timeline.messageItems.last?.offer?.responses == [.withdraw])
        #expect(model.actions(for: counter.key).contains(.resend))
        await model.resend(counter.key)
        #expect(model.failure == nil)
        #expect(await service.calls.contains(.resend(counter.key)))
    }

    @Test("A step out of turn or after the end isn't sent, and a failure says which step the offer doesn't allow")
    func refusesOutOfTurn() async {
        let service = ScriptedConversationService(messages: [
            offerStep(.make, 500, by: you, offer: firstOffer, at: 10),
            offerStep(.make, 300, by: asha, offer: secondOffer, at: 20),
            offerStep(.decline, by: you, offer: secondOffer, at: 30)
        ])
        let model = makeModel(service)
        await model.start()
        await model.respond(to: firstOffer, with: .accept)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.accept))
        await model.respond(to: firstOffer, with: .counter, amount: 450)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.counter))
        await model.respond(to: secondOffer, with: .accept)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.accept))
        await model.respond(to: firstOffer, with: .make)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.make))
        #expect(model.failure?.operation == .send)
        #expect(await sentSteps(service).map(\.0.step) == [])
    }

    @Test("An answer to an offer the timeline doesn't show isn't sent")
    func unknownOffer() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        await model.respond(to: firstOffer, with: .decline)
        #expect(model.failure?.error as? ConversationError == .messageNotShown)
        #expect(await sentSteps(service).isEmpty)
    }

    @Test("The app's offer policy hides answers on the card, and the model refuses those it hides")
    func policyNarrows() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service, offerPolicy: { offer, _ in offer.bidCount < 2 ? [.accept, .decline] : [] })
        await model.start()
        #expect(model.item("make")?.offer?.responses == [.accept, .decline])
        await model.respond(to: firstOffer, with: .counter, amount: 450)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.counter))
        #expect(await sentSteps(service).isEmpty)
        await model.respond(to: firstOffer, with: .accept)
        #expect(await sentSteps(service).map(\.0.step) == [.accept])
    }

    @Test("An open offer lapses on the injected clock while it shows, and can't be accepted after")
    func lapsesWhileShown() async {
        let clock = ManualClock()
        let service = ScriptedConversationService(messages: [
            offerStep(.make, 500, by: asha, id: "make", lapsingAt: 60, at: 0)
        ])
        let model = makeModel(service, clock: clock, now: { clock.date })
        await model.start()
        #expect(model.item("make")?.offer?.state == .open)
        clock.advance(by: .seconds(59))
        await settle()
        #expect(model.item("make")?.offer?.state == .open)
        clock.advance(by: .seconds(1))
        #expect(await eventually { model.item("make")?.offer?.state == .expired })
        #expect(model.item("make")?.offer?.responses == [])
        await model.respond(to: firstOffer, with: .accept)
        #expect(model.failure?.error as? ConversationError == .offerNotAllowed(.accept))
        #expect(await sentSteps(service).isEmpty)
    }

    @Test("A step out of turn that arrives changes nothing on the card, and shows as its words")
    func strayStepArrives() async {
        let service = ScriptedConversationService(messages: [offerStep(.make, 500, by: asha, id: "make", at: 10)])
        let model = makeModel(service)
        await model.start()
        await service.deliver(offerStep(.accept, 500, by: asha, id: "stray", at: 20))
        #expect(await eventually { model.item("stray") != nil })
        #expect(model.item("stray")?.offer == nil)
        #expect(model.item("stray")?.text == "accept")
        #expect(model.item("make")?.offer?.state == .open)
    }
}
