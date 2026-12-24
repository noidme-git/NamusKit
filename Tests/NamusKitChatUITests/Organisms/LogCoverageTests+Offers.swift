import Foundation
import NamusKitChatUI
import NamusKitCoreTesting
import Testing

// MARK: - Offers

extension LogCoverageTests {
    @Test("Offers log each step sent, turned down or ignored, by its kind alone: never an amount or a subject")
    func offersLog() async throws {
        let clock = ManualClock()
        let service = ScriptedConversationService(messages: [
            offerStep(.make, 4_517, by: asha, id: "zebra-make", at: 0),
            offerStep(.accept, 4_517, by: asha, id: "zebra-stray", at: 1)
        ])
        let model = ConversationModel(
            conversationID: chat.id,
            service: service,
            people: TestPeople(),
            calendar: utc,
            clock: clock,
            now: { clock.date },
            log: log
        )
        await model.respond(to: firstOffer, with: .accept)
        await model.start()
        let subject = try #require(ConversationRecord.Subject(rawValue: "zebra-item"))
        await model.makeOffer(amount: 4_519, currencyCode: "INR", subject: subject, expirationDate: at(60))
        await model.makeOffer(amount: 0, currencyCode: "INR")
        await model.respond(to: secondOffer, with: .decline)
        await model.respond(to: firstOffer, with: .withdraw)
        await model.respond(to: firstOffer, with: .counter, amount: 4_513)
        // Both steps sent show before the clock moves, so the offer lapses by the wait, not by a later layout.
        #expect(await eventually { model.timeline.messageItems.count == 4 })
        clock.advance(by: .seconds(60))
        #expect(await eventually { model.timeline.messageItems.contains { $0.offer?.state == .expired } })

        let offerToken = token(firstOffer)
        expectEntry(.warning, "Not open: nothing sent for accepting an offer")
        expectEntry(.warning, "A step accepting an offer came out of turn: it's ignored")
        expectEntry(.info, "an offer step making, a reply false")
        expectEntry(.info, "an offer step countering, a reply false")
        expectEntry(.warning, "Turned down making an offer: the step breaks a rule of steps, nothing sent")
        expectEntry(.warning, "Offer \(token(secondOffer)): turned down declining it, it isn't shown")
        expectEntry(.warning, "Offer \(offerToken): turned down withdrawing it, the offer doesn't allow it now")
        expectEntry(.debug, "An open offer lapsed: the timeline shows it")
        expectNothingPersonal()
        let ignored = sink.entries.filter { $0.message.contains("came out of turn") }
        #expect(ignored.count == 1)
        for entry in sink.entries {
            let words = entry.message.replacing(/<id:[0-9a-f]{6}>/, with: "")
            #expect(!words.contains("451") && !words.contains("4,51") && !words.contains("₹"), "\(entry.message)")
        }
    }
}
