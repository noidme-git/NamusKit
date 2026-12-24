import Foundation
import Testing
@testable import NamusKitMessaging

/// One step of an offer: which steps name an amount, the currency, the subject, the expiry, and the ID every step of
/// one offer shares.
struct MessageOfferTests {
    private let id = Message.Offer.ID()

    // MARK: Amounts

    @Test(
        "Making or countering an offer names an amount above zero",
        arguments: [Message.Offer.Step.make, .counter], [nil, 0, -1, Decimal.nan] as [Decimal?]
    )
    func openingStepNeedsAnAmountAboveZero(step: Message.Offer.Step, amount: Decimal?) {
        #expect(Message.Offer(id: id, step: step, amount: amount, currencyCode: "EUR") == nil)
        #expect(Message.Offer(id: id, step: step, amount: Decimal(string: "0.01"), currencyCode: "EUR")?.amount
            == Decimal(string: "0.01"))
    }

    @Test("Accepting an offer names the amount it accepts", arguments: [nil, 0, -5] as [Decimal?])
    func acceptNamesTheAcceptedAmount(refused: Decimal?) throws {
        #expect(Message.Offer(id: id, step: .accept, amount: refused, currencyCode: "EUR") == nil)
        let accept = try #require(Message.Offer(id: id, step: .accept, amount: 4_500, currencyCode: "EUR"))
        #expect(accept.amount == 4_500)
    }

    @Test("Declining or withdrawing an offer names no amount", arguments: [Message.Offer.Step.decline, .withdraw])
    func closingStepNamesNoAmount(step: Message.Offer.Step) throws {
        #expect(Message.Offer(id: id, step: step, amount: 4_500, currencyCode: "EUR") == nil)
        let closing = try #require(Message.Offer(id: id, step: step, amount: nil, currencyCode: "EUR"))
        #expect(closing.amount == nil)
        #expect(closing.step == step)
    }

    // MARK: Currency

    @Test(
        "A currency code is three letters, A to Z",
        arguments: ["", "EU", "EURO", "eur", "E1R", "ÉUR", "€UR", " EU"]
    )
    func currencyIsThreeCapitalLetters(refused: String) throws {
        #expect(Message.Offer(id: id, step: .make, amount: 1, currencyCode: refused) == nil)
        let offer = try #require(Message.Offer(id: id, step: .make, amount: 1, currencyCode: "XTS"))
        #expect(offer.currencyCode == "XTS")
    }

    // MARK: Subject

    @Test("An offer is about the conversation's own subject unless it names another")
    func subjectIsTheConversationsUnlessNamed() throws {
        let own = try #require(Message.Offer(id: id, step: .make, amount: 1, currencyCode: "EUR"))
        let bicycle = Conversation.Subject("item-7")
        let named = try #require(
            Message.Offer(id: id, step: .decline, amount: nil, currencyCode: "EUR", subject: bicycle)
        )

        #expect(own.subject == nil)
        #expect(named.subject == bicycle)
    }

    // MARK: Expiry

    @Test("An offer that's open can lapse", arguments: [Message.Offer.Step.make, .counter])
    func openStepCanLapse(step: Message.Offer.Step) throws {
        let lapses = Date(timeIntervalSince1970: 1_800_000_000)
        let offer = try #require(
            Message.Offer(id: id, step: step, amount: 1, currencyCode: "EUR", expirationDate: lapses)
        )

        #expect(offer.expirationDate == lapses)
        #expect(Message.Offer(id: id, step: step, amount: 1, currencyCode: "EUR")?.expirationDate == nil)
    }

    @Test(
        "Accepting, declining or withdrawing ends an offer, so it names no expiry",
        arguments: [(.accept, 1), (.decline, nil), (.withdraw, nil)] as [(Message.Offer.Step, Decimal?)]
    )
    func endingStepNamesNoExpiry(step: Message.Offer.Step, amount: Decimal?) {
        let lapses = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(Message.Offer(id: id, step: step, amount: amount, currencyCode: "EUR", expirationDate: lapses) == nil)
        #expect(Message.Offer(id: id, step: step, amount: amount, currencyCode: "EUR") != nil)
    }

    @Test("An expiry is kept to the whole second, as it travels")
    func expiryIsKeptToTheWholeSecond() throws {
        let offer = try #require(Message.Offer(
            id: id, step: .make, amount: 1, currencyCode: "EUR",
            expirationDate: Date(timeIntervalSince1970: 1_800_000_000.75)
        ))

        #expect(offer.expirationDate == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("An expiry before 1970 is kept as 1970, the earliest that travels")
    func expiryBefore1970IsKeptAs1970() throws {
        let offer = try #require(Message.Offer(
            id: id, step: .counter, amount: 1, currencyCode: "EUR",
            expirationDate: Date(timeIntervalSince1970: -86_400.5)
        ))

        #expect(offer.expirationDate == Date(timeIntervalSince1970: 0))
    }

    // MARK: ID

    @Test("Every step of one offer carries the ID its first step was given")
    func stepsOfOneOfferShareItsID() throws {
        let make = try #require(Message.Offer(id: id, step: .make, amount: 5_000, currencyCode: "EUR"))
        let counter = try #require(Message.Offer(id: make.id, step: .counter, amount: 4_500, currencyCode: "EUR"))

        #expect(counter.id == make.id)
        #expect(counter != make)
        #expect(Message.Offer.ID() != make.id)
    }

    @Test("An offer's ID is text a wire carries, checked once", arguments: ["", String(repeating: "o", count: 129)])
    func idRefusesWhatAWireCannotCarry(refused: String) throws {
        #expect(Message.Offer.ID(rawValue: refused) == nil)
        #expect(Message.Offer.ID(rawValue: String(repeating: "o", count: 128)) != nil)

        let data = try JSONEncoder().encode(refused)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Message.Offer.ID.self, from: data) }
    }

    @Test("An offer's ID is coded as its bare text, and a new one is a random UUID's")
    func idIsCodedAsItsText() throws {
        let given = try #require(Message.Offer.ID(rawValue: "offer-1"))
        let data = try JSONEncoder().encode(given)

        #expect(String(bytes: data, encoding: .utf8) == #""offer-1""#)
        #expect(try JSONDecoder().decode(Message.Offer.ID.self, from: data) == given)
        #expect(given.description == "offer-1")
        #expect(UUID(uuidString: id.rawValue) != nil)
        #expect(id.rawValue == id.rawValue.lowercased())
    }
}
