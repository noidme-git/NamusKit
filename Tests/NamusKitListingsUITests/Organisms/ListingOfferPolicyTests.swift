import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// A conversation's offers under the listing's rules: each step the conversation carries reaches the centre, which
/// keeps the offer, and an offer's card offers only the answers the rules allow on the centre's offer: no counter at
/// the last round, none on a price that takes no offers, none once the answer window passed, and none where the
/// conversation and the centre disagree. It drives a started centre over the in-memory service, so it sits with the
/// organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ListingOfferPolicyTests {
    static let chat = ConversationRecord.ID.sample("chat-1")
    static let offerID = MessageRecord.Offer.ID.sample("offer-1")
    static let negotiable = Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true)

    let clock = ManualClock(startDate: Samples.now)
    let service: InMemoryListingService
    let center: ListingCenter
    let policy: ListingOfferPolicy

    init() async throws {
        try await self.init(rules: .standard)
    }

    /// The seller's policy for the bicycle at `pricing`, over a started centre that applies `rules`. The policy is
    /// given no rules of its own, so it answers by the centre's.
    init(rules: ListingOffer.Negotiation, pricing: Listing.Pricing = negotiable, log: Log = .disabled) async throws {
        let clock = clock
        service = InMemoryListingService(
            account: Samples.seller, categories: [Samples.category], listings: [Samples.bicycle(pricing: pricing)],
            negotiation: rules, now: { clock.date }
        )
        center = ListingCenter(
            service: service, account: Samples.seller, store: InMemoryFileStore(),
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt,
            policy: ListingCenter.Policy(negotiation: rules), clock: clock, now: { clock.date }
        )
        try await center.start()
        await center.refresh([.ownListings])
        policy = ListingOfferPolicy(center: center, listingID: Samples.bicycle().id, now: { clock.date }, log: log)
    }

    /// A message in the conversation, as the seller sees it, carrying a step of the offer by `author` at `date`.
    static func message(
        _ id: String,
        by author: PersonID,
        _ step: OfferSummary.Step,
        _ amount: Decimal?,
        currencyCode: String = "EUR",
        subject: ConversationRecord.Subject? = nil,
        at date: Date = Samples.now,
        status: DeliveryStatus? = .sent
    ) -> MessageRecord {
        guard let offer = MessageRecord.Offer(
            id: offerID, step: step, amount: amount, currencyCode: currencyCode, subject: subject
        ) else {
            preconditionFailure("The sample step \(step) breaks a rule of steps")
        }
        let isSeller = author == Samples.seller
        return MessageRecord(
            key: MessageRecord.Key(conversationID: chat, author: author, id: .sample(id)),
            direction: isSeller ? .outgoing : .incoming,
            sentDate: date,
            body: MessageRecord.Body(text: "An offer's step", offer: offer),
            status: isSeller ? status : nil
        )
    }

    /// The buyer's offer of 400 euros, made now.
    static let make = message("m-1", by: Samples.buyer, .make, 400)

    /// The offer as the conversation, a direct one between buyer and seller, folds `messages` at `date`.
    static func folded(_ messages: [MessageRecord], at date: Date = Samples.now) throws -> OfferProgress.Negotiation {
        try #require(OfferProgress(messages, in: .direct, at: date).negotiation(offerID))
    }

    // MARK: The answers

    @Test("On the seller's turn the rules allow a counter, accept and decline, and the buyer may withdraw")
    func turns() async throws {
        let offer = try #require(try await policy.receive(Self.make))
        #expect(offer.state == .made)
        let chat = try Self.folded([Self.make])
        #expect(Set(policy.answers(to: chat, by: Samples.seller)) == [.counter, .accept, .decline])
        #expect(policy.answers(to: chat, by: Samples.buyer) == [.withdraw])
        #expect(policy.answers(to: chat, by: Samples.stranger).isEmpty)
    }

    @Test("At the last round of the centre's rules there's no counter, only accept and decline")
    func lastRound() async throws {
        let suite = try await ListingOfferPolicyTests(rules: ListingOffer.Negotiation(maximumRounds: 2))
        let counter = Self.message("m-2", by: Samples.seller, .counter, 420, at: Samples.now.addingTimeInterval(60))
        _ = try await suite.policy.receive(Self.make)
        #expect(try await suite.policy.receive(counter)?.rounds.count == 2)
        let chat = try Self.folded([Self.make, counter], at: Samples.now.addingTimeInterval(60))
        #expect(Set(suite.policy.answers(to: chat, by: Samples.buyer)) == [.accept, .decline])
    }

    @Test("An offer on a price that takes no offers is refused, and its card offers no answers")
    func priceTakesNoOffers() async throws {
        let suite = try await ListingOfferPolicyTests(
            rules: .standard, pricing: Listing.Pricing(amount: 450, currencyCode: "EUR")
        )
        await #expect(throws: ListingsError.notAllowed) { try await suite.policy.receive(Self.make) }
        #expect(suite.policy.answers(to: try Self.folded([Self.make]), by: Samples.seller).isEmpty)
    }

    @Test("Once the answer window passes, the card offers no answers, though the conversation's step named no expiry")
    func answerWindow() async throws {
        let suite = try await ListingOfferPolicyTests(rules: ListingOffer.Negotiation(answerWindow: .seconds(3_600)))
        _ = try await suite.policy.receive(Self.make)
        let chat = try Self.folded([Self.make])
        #expect(suite.policy.answers(to: chat, by: Samples.seller).isEmpty == false)
        suite.clock.advance(by: .seconds(3_601))
        #expect(chat.isOpen)
        #expect(suite.policy.answers(to: chat, by: Samples.seller).isEmpty)
    }

    @Test("An offer the centre doesn't hold offers no answers")
    func notHeld() throws {
        #expect(policy.answers(to: try Self.folded([Self.make]), by: Samples.seller).isEmpty)
    }

    @Test("Where the conversation shows another amount than the centre's offer, the card offers no answers")
    func disagreement() async throws {
        let suite = try await ListingOfferPolicyTests(rules: ListingOffer.Negotiation(maximumRounds: 1))
        let counter = Self.message("m-2", by: Samples.seller, .counter, 420, at: Samples.now.addingTimeInterval(60))
        _ = try await suite.policy.receive(Self.make)
        await #expect(throws: ListingsError.limitReached) { try await suite.policy.receive(counter) }
        let chat = try Self.folded([Self.make, counter], at: Samples.now.addingTimeInterval(60))
        #expect(chat.amount == 420)
        #expect(suite.policy.answers(to: chat, by: Samples.buyer).isEmpty)
    }

    @Test("An accept ends the offer, and its card offers no answers after it")
    func accepted() async throws {
        let counter = Self.message("m-2", by: Samples.seller, .counter, 420, at: Samples.now.addingTimeInterval(60))
        let accept = Self.message("m-3", by: Samples.buyer, .accept, 420, at: Samples.now.addingTimeInterval(120))
        _ = try await policy.receive(Self.make)
        _ = try await policy.receive(counter)
        #expect(try await policy.receive(accept)?.state == .accepted)
        let chat = try Self.folded([Self.make, counter], at: Samples.now.addingTimeInterval(60))
        #expect(policy.answers(to: chat, by: Samples.buyer).isEmpty)
    }

    @Test("An offer the centre gets another way is answered by its rules too")
    func heldElsewhere() async throws {
        let step = ListingOffer.Step.make(
            .sample("offer-1"), listing: Samples.bicycle().id, amount: 400, currencyCode: "EUR"
        )
        _ = try await center.receive(step, from: Samples.buyer, at: Samples.now)
        let chat = try Self.folded([Self.make])
        #expect(await eventually { policy.answers(to: chat, by: Samples.seller).isEmpty == false })
    }

    @Test("The answers are the conversation model's offer policy as they are")
    func fitsTheModel() {
        let offerPolicy: @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] = policy.answers
        _ = offerPolicy
    }

    // MARK: What reaches the centre

    @Test("With the backend out of reach, a step reaches the centre on the listing it holds, and nothing is read")
    func backendOutOfReach() async throws {
        await service.setError(.networkUnavailable, for: .listing)
        let offer = try #require(try await policy.receive(Self.make))
        #expect(offer.state == .made)
        let chat = try Self.folded([Self.make])
        #expect(Set(policy.answers(to: chat, by: Samples.seller)) == [.counter, .accept, .decline])
        #expect(await service.requests.contains { $0.kind == .listing } == false)
    }

    @Test("A step dated further ahead than the clocks may differ is refused, and the centre keeps nothing")
    func fromTheFuture() async throws {
        let ahead = Self.message("m-1", by: Samples.buyer, .make, 400, at: Samples.now.addingTimeInterval(3_600))
        await #expect(throws: ListingsError.notAllowed) { try await policy.receive(ahead) }
        #expect(await center.snapshot.offers.isEmpty)
    }

    @Test("A message with no offer, a deleted one, or the person's own still on its way or failed reaches nothing")
    func passedOver() async throws {
        let words = MessageRecord(
            key: MessageRecord.Key(conversationID: Self.chat, author: Samples.buyer, id: .sample("m-0")),
            direction: .incoming, sentDate: Samples.now, body: MessageRecord.Body(text: "Is it still for sale?")
        )
        var deleted = Self.make
        deleted.isDeleted = true
        let pending = Self.message("m-4", by: Samples.seller, .make, 400, status: .pending)
        let failed = Self.message("m-5", by: Samples.seller, .make, 400, status: .failed)
        for message in [words, deleted, pending, failed] {
            #expect(try await policy.receive(message) == nil)
        }
        #expect(await center.snapshot.offers.isEmpty)
    }

    @Test("An offer about another subject than this listing isn't this listing's")
    func anotherSubject() async throws {
        let other = Self.message("m-1", by: Samples.buyer, .make, 400, subject: .sample("bike-2"))
        #expect(try await policy.receive(other) == nil)
        let same = Self.message("m-1", by: Samples.buyer, .make, 400, subject: .sample("bike-1"))
        #expect(try await policy.receive(same)?.state == .made)
    }
}
