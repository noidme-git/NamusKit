import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI
import Testing

/// A conversation's offer steps, folded by offer in history order, say whose turn it is, the latest amount, and how
/// each offer ended: accepted, declined, withdrawn, or lapsed by the date given. A step out of turn or after the end
/// changes nothing, and is reported by its kind.
struct OfferProgressTests {
    @Test("A make opens an offer: its maker may withdraw it, and anyone else may accept, counter or decline")
    func makeOpens() throws {
        let progress = OfferProgress([offerStep(.make, 500, by: asha, lapsingAt: 600)], in: .direct, at: at(10))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.opener == asha.id)
        #expect(offer.bidder == asha.id)
        #expect(offer.counterparty == nil)
        #expect(offer.amount == 500)
        #expect(offer.currencyCode == "INR")
        #expect(offer.expirationDate == at(600))
        #expect(offer.bidCount == 1)
        #expect(offer.outcome == nil)
        #expect(offer.isOpen)
        #expect(offer.responses(for: asha.id) == [.withdraw])
        #expect(offer.responses(for: you.id) == [.accept, .counter, .decline])
        #expect(progress.ignored.isEmpty)
    }

    @Test("A counter passes the turn back, names the latest amount and sets its own lapse")
    func counterPassesTheTurn() throws {
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, lapsingAt: 600, at: 0),
            offerStep(.counter, 450, by: you, at: 10)
        ], in: .direct, at: at(20))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.opener == asha.id)
        #expect(offer.counterparty == you.id)
        #expect(offer.bidder == you.id)
        #expect(offer.amount == 450)
        #expect(offer.expirationDate == nil)
        #expect(offer.bidCount == 2)
        #expect(offer.responses(for: you.id) == [.withdraw])
        #expect(offer.responses(for: asha.id) == [.accept, .counter, .decline])
    }

    @Test(
        "Accepting, declining and withdrawing end the offer, and nobody may answer it after",
        arguments: [
            (OfferSummary.Step.accept, Decimal?.some(500), "you", OfferProgress.Outcome.accepted),
            (.decline, nil, "you", .declined),
            (.withdraw, nil, "asha", .withdrawn)
        ]
    )
    func endings(step: OfferSummary.Step, amount: Decimal?, by name: String, outcome: OfferProgress.Outcome) throws {
        let person = name == "you" ? you : asha
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, at: 0),
            offerStep(step, amount, by: person, at: 10)
        ], in: .direct, at: at(20))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.outcome == outcome)
        #expect(!offer.isOpen)
        #expect(offer.amount == 500)
        #expect(offer.responses(for: you.id).isEmpty)
        #expect(offer.responses(for: asha.id).isEmpty)
        #expect(progress.ignored.isEmpty)
    }

    @Test("A step out of turn changes nothing, and is reported by its kind")
    func outOfTurn() throws {
        let ownAccept = offerStep(.accept, 500, by: asha, id: "own-accept", at: 10)
        let othersWithdrawal = offerStep(.withdraw, by: you, id: "their-withdrawal", at: 20)
        let ownCounter = offerStep(.counter, 450, by: asha, id: "own-counter", at: 30)
        let secondMake = offerStep(.make, 400, by: you, id: "second-make", at: 40)
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, at: 0),
            ownAccept, othersWithdrawal, ownCounter, secondMake
        ], in: .direct, at: at(50))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.isOpen)
        #expect(offer.amount == 500)
        #expect(offer.bidder == asha.id)
        #expect(offer.bidCount == 1)
        #expect(progress.ignored == [
            OfferProgress.IgnoredStep(message: ownAccept.key, step: .accept, reason: .outOfTurn),
            OfferProgress.IgnoredStep(message: othersWithdrawal.key, step: .withdraw, reason: .outOfTurn),
            OfferProgress.IgnoredStep(message: ownCounter.key, step: .counter, reason: .outOfTurn),
            OfferProgress.IgnoredStep(message: secondMake.key, step: .make, reason: .outOfTurn)
        ])
    }

    @Test("In a direct conversation, the person's own failed step counts for nothing, as the other side never got it")
    func failedOwnStep() throws {
        let make = offerStep(.make, 500, by: asha, at: 0)
        var counter = offerStep(.counter, 450, by: you, at: 10)
        counter.status = .failed
        let progress = OfferProgress([make, counter], in: .direct, at: at(20))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.bidder == asha.id)
        #expect(offer.amount == 500)
        #expect(offer.counterparty == nil)
        #expect(offer.responses(for: you.id) == [.accept, .counter, .decline])
        #expect(progress.summary(of: make, for: you.id)?.state == .open)
        #expect(progress.summary(of: counter, for: you.id) == nil)
        #expect(progress.ignored.isEmpty)
        counter.status = .pending
        #expect(OfferProgress([make, counter], in: .direct, at: at(20)).negotiation(firstOffer)?.bidder == you.id)
    }

    @Test("In a group, the person's own step that failed still counts: it may have reached the offer's other side")
    func failedOwnStepInAGroup() throws {
        let make = offerStep(.make, 500, by: asha, at: 0, in: team.id)
        var counter = offerStep(.counter, 450, by: you, at: 10, in: team.id)
        counter.status = .failed
        let progress = OfferProgress([make, counter], in: .group, at: at(20))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.bidder == you.id)
        #expect(offer.amount == 450)
        #expect(offer.counterparty == you.id)
        #expect(offer.responses(for: asha.id) == [.accept, .counter, .decline])
        #expect(offer.responses(for: you.id) == [.withdraw])
        #expect(progress.summary(of: make, for: you.id)?.state == .countered)
        #expect(progress.summary(of: counter, for: you.id)?.responses == [.withdraw])
        #expect(progress.ignored.isEmpty)
    }

    @Test("In a group, once someone answers an offer, only its two sides take steps")
    func twoSides() throws {
        let third = offerStep(.accept, 450, by: ravi, id: "third", at: 20, in: team.id)
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, at: 0, in: team.id),
            offerStep(.counter, 450, by: you, at: 10, in: team.id),
            third
        ], in: .group, at: at(30))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.isOpen)
        #expect(offer.responses(for: ravi.id).isEmpty)
        #expect(offer.responses(for: asha.id) == [.accept, .counter, .decline])
        #expect(progress.ignored.map(\.reason) == [.outOfTurn])
    }

    @Test("A step after the end changes nothing, and is reported by its kind")
    func afterTheEnd() throws {
        let late = offerStep(.counter, 450, by: asha, id: "late", at: 20)
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, at: 0),
            offerStep(.decline, by: you, at: 10),
            late
        ], in: .direct, at: at(30))
        #expect(progress.negotiation(firstOffer)?.outcome == .declined)
        #expect(progress.ignored == [OfferProgress.IgnoredStep(message: late.key, step: .counter, reason: .afterEnd)])
    }

    @Test("An answer to an offer whose make isn't among the messages is reported, and opens nothing")
    func unknownOffer() {
        let answer = offerStep(.accept, 500, by: you, id: "answer")
        let progress = OfferProgress([answer], in: .direct, at: at(10))
        #expect(progress.negotiations.isEmpty)
        #expect(progress.ignored == [
            OfferProgress.IgnoredStep(message: answer.key, step: .accept, reason: .unknownOffer)
        ])
    }

    @Test("Accepting another amount than the latest, or a step in another currency, changes nothing")
    func mismatched() throws {
        let staleAccept = offerStep(.accept, 500, by: asha, id: "stale", at: 20)
        let otherCurrency = offerStep(.counter, 6, by: asha, id: "dollars", currencyCode: "USD", at: 30)
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, at: 0),
            offerStep(.counter, 450, by: you, at: 10),
            staleAccept, otherCurrency
        ], in: .direct, at: at(40))
        let offer = try #require(progress.negotiation(firstOffer))
        #expect(offer.isOpen)
        #expect(offer.amount == 450)
        #expect(progress.ignored.map(\.reason) == [.mismatched, .mismatched])
    }

    @Test("An open offer lapses at its expiry by the date given, and a step at or after it changes nothing")
    func lapses() throws {
        let opening = offerStep(.make, 500, by: asha, lapsingAt: 60, at: 0)
        #expect(OfferProgress([opening], in: .direct, at: at(59)).negotiation(firstOffer)?.isOpen == true)
        let lapsed = try #require(OfferProgress([opening], in: .direct, at: at(60)).negotiation(firstOffer))
        #expect(lapsed.outcome == .expired)
        #expect(lapsed.responses(for: you.id).isEmpty)

        let tooLate = offerStep(.accept, 500, by: you, id: "too-late", at: 60)
        let progress = OfferProgress([opening, tooLate], in: .direct, at: at(61))
        #expect(progress.negotiation(firstOffer)?.outcome == .expired)
        #expect(progress.ignored == [OfferProgress.IgnoredStep(message: tooLate.key, step: .accept, reason: .afterEnd)])
    }

    @Test("The next lapse is the earliest expiry of an open offer still ahead of the date")
    func nextExpiry() {
        let messages = [
            offerStep(.make, 500, by: asha, offer: firstOffer, lapsingAt: 90, at: 0),
            offerStep(.make, 300, by: you, offer: secondOffer, lapsingAt: 60, at: 10)
        ]
        #expect(OfferProgress(messages, in: .direct, at: at(20)).nextExpirationDate == at(60))
        #expect(OfferProgress(messages, in: .direct, at: at(60)).nextExpirationDate == at(90))
        #expect(OfferProgress(messages, in: .direct, at: at(90)).nextExpirationDate == nil)
    }

    @Test("Each offer is folded by its own identifier, in the order they opened; deleted steps and words don't count")
    func severalOffers() {
        var withdrawn = offerStep(.withdraw, by: asha, offer: firstOffer, at: 30)
        withdrawn.isDeleted = true
        withdrawn.body = MessageRecord.Body(text: "")
        let progress = OfferProgress([
            offerStep(.make, 500, by: asha, offer: firstOffer, at: 0),
            incoming("Is it still there?", at: 5),
            offerStep(.make, 300, by: you, offer: secondOffer, at: 10),
            offerStep(.accept, 300, by: asha, offer: secondOffer, at: 20),
            withdrawn
        ], in: .direct, at: at(40))
        #expect(progress.negotiations.map(\.id) == [firstOffer, secondOffer])
        #expect(progress.negotiation(firstOffer)?.isOpen == true)
        #expect(progress.negotiation(secondOffer)?.outcome == .accepted)
        #expect(progress.ignored.isEmpty)
    }
}
