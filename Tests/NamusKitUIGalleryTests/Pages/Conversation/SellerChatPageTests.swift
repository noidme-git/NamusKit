import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation with a seller about something on sale: the questions offered before the first one, offers below
/// the price once the seller answers, answers to the seller's counteroffer, none for a product sold out; each offer
/// as the kit's card and each answer from it; the product pinned over the conversation; what each state writes (never
/// a name, what anyone wrote or an amount); and its drawing in both directions and at the largest text size.
@MainActor
struct SellerChatPageTests {
    private let now = SampleChats.moment

    /// What a log must never hold: the seller's name, the shop's words, what anyone wrote and the amounts offered.
    private var hidden: [String] {
        let chats = SellerChatState.allCases.map { SellerChat($0, now: now) }
        let words = chats.flatMap(\.thread.messages).compactMap(\.content.excerpt)
        let amounts = ["2,199", "2199", "2,100", "2100", "2,000", "2000", "1,900", "1900", "1,800", "1800"]
        return [SampleShop.seller.name] + words + amounts + SellerChat.questions + SellerChat.answers
            + PageChecks.shopWords
    }

    @Test("Before the first question nothing is written, and the questions to ask are offered, each filling the field")
    func firstQuestion() {
        var chat = SellerChat(.firstQuestion, now: now)
        #expect(chat.thread.messages.isEmpty)
        #expect(chat.thread.phase == .empty)
        #expect(chat.suggestions == SellerChat.questions.map(SellerSuggestion.words))
        chat.choose(0, at: now)
        #expect(chat.thread.draft == "Is this still available?")
        #expect(chat.thread.messages.isEmpty, "a question waits in the field for the person to send it")
    }

    @Test("Once the seller answers, offers below the price are offered, rounded down to a hundred, each made at once")
    func offers() throws {
        var chat = SellerChat(.answered, now: now)
        #expect(chat.suggestions == [.offer(2_000), .offer(1_900), .offer(1_800)])
        chat.choose(1, at: now)
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.content == .offer(SampleOfferStep(offer: sent.id, .make, amount: 1_900)))
        #expect(sent.content.excerpt == "Offered ₹1,900", "a list's row and a quote read the text it's sent with")
        #expect(sent.isMine)
        #expect(sent.status == .pending)
        #expect(chat.thread.offer(of: sent) == OfferSummary(
            id: sent.id, step: .make, price: SampleShop.rupees(1_900), state: .open, isFromYou: true
        ))
        #expect(chat.suggestions.isEmpty, "while the offer waits for the seller, nothing more is offered")
    }

    /// The offers showed in their bubbles as a price with the gallery's own caption, so no one could answer one:
    /// every answer was words in the field.
    @Test("Each offer shows as the kit's card: the person's own waits, countered it says so, the seller's is theirs")
    func offerCards() throws {
        let waiting = SellerChat(.offer, now: now).thread
        let own = try #require(waiting.messages.last)
        #expect(waiting.entry(for: own, run: .alone).offer == OfferSummary(
            id: "s3", step: .make, price: SampleShop.rupees(2_000), state: .open, isFromYou: true
        ))
        let reply = SellerChat(.reply, now: now).thread
        let made = try #require(reply.messages.first { $0.id == "s3" })
        let countered = try #require(reply.messages.first { $0.id == "s4" })
        #expect(reply.offer(of: made)?.state == .countered)
        #expect(reply.offer(of: countered) == OfferSummary(
            id: "s3", step: .counter, price: SampleShop.rupees(2_100), state: .open, isFromYou: false
        ))
        #expect(reply.entry(for: try #require(reply.messages.last), run: .alone).offer == nil, "words have no card")
    }

    @Test("Accept answers the seller's counteroffer with a step of its own; the card then says accepted")
    func accept() throws {
        var chat = SellerChat(.reply, now: now)
        chat.thread.perform(.respond("s4", .accept), at: now)
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.content == .offer(SampleOfferStep(offer: "s3", .accept, amount: 2_100)))
        #expect(sent.content.excerpt == "Accepted the offer of ₹2,100")
        #expect(chat.thread.offer(of: sent) == nil, "an answer shows as its text, not as a card")
        let countered = try #require(chat.thread.messages.first { $0.id == "s4" })
        #expect(chat.thread.offer(of: countered)?.state == .accepted)
        #expect(chat.suggestions.isEmpty, "once the person answers, nothing more is suggested")
        chat.thread.perform(.respond("s4", .decline), at: now)
        #expect(chat.thread.messages.last == sent, "an offer that ended takes no other answer")
    }

    @Test("Counter asks for the person's amount, the seller's in the field; it goes as their own counteroffer")
    func counter() throws {
        var chat = SellerChat(.reply, now: now)
        let before = chat.thread.messages
        chat.thread.perform(.respond("s4", .counter), at: now)
        #expect(chat.thread.countering?.price == SampleShop.rupees(2_100), "the sheet opens with the seller's amount")
        #expect(chat.thread.messages == before, "nothing goes until the person sends an amount")
        chat.thread.perform(.counter(2_050), at: now)
        #expect(chat.thread.countering == nil, "the sheet closes once the amount went")
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.content == .offer(SampleOfferStep(offer: "s3", .counter, amount: 2_050)))
        #expect(chat.thread.offer(of: sent) == OfferSummary(
            id: "s3", step: .counter, price: SampleShop.rupees(2_050), state: .open, isFromYou: true
        ))
        let seller = try #require(chat.thread.messages.first { $0.id == "s4" })
        #expect(chat.thread.offer(of: seller)?.state == .countered)
    }

    @Test("Closing the counteroffer's sheet without an amount sends nothing")
    func counterClosed() {
        var chat = SellerChat(.reply, now: now)
        let before = chat.thread.messages
        chat.thread.perform(.respond("s4", .counter), at: now)
        chat.thread.perform(.cancelCounter, at: now)
        #expect(chat.thread.countering == nil)
        chat.thread.perform(.counter(2_050), at: now)
        #expect(chat.thread.messages == before, "an amount after the sheet closed goes nowhere")
    }

    @Test("Withdraw takes back the person's own open offer; answers that aren't theirs to give change nothing")
    func withdraw() throws {
        var chat = SellerChat(.offer, now: now)
        let before = chat.thread.messages
        chat.thread.perform(.respond("s3", .accept), at: now)
        chat.thread.perform(.respond("s3", .counter), at: now)
        #expect(chat.thread.messages == before, "the person can't accept or counter their own offer")
        #expect(chat.thread.countering == nil)
        chat.thread.perform(.respond("s3", .withdraw), at: now)
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.content == .offer(SampleOfferStep(offer: "s3", .withdraw)))
        #expect(sent.content.excerpt == "Withdrew the offer")
        let made = try #require(chat.thread.messages.first { $0.id == "s3" })
        #expect(chat.thread.offer(of: made)?.state == .withdrawn)
    }

    @Test("While the person's offer waits nothing is suggested; the seller's counteroffer brings answers to it")
    func sellerPrice() {
        #expect(SellerChat(.offer, now: now).suggestions.isEmpty)
        var chat = SellerChat(.reply, now: now)
        #expect(chat.sellerPrice == 2_100)
        #expect(chat.suggestions == SellerChat.answers.map(SellerSuggestion.words))
        chat.choose(0, at: now)
        #expect(chat.thread.draft == "Deal!")
        chat.thread.perform(.send, at: now)
        #expect(chat.suggestions.isEmpty, "once the person answers, the conversation goes on in their words")
    }

    @Test("A product sold out takes no offers, and its pinned card says so")
    func soldOut() {
        let chat = SellerChat(.soldOut, now: now)
        #expect(chat.suggestions.isEmpty)
        #expect(chat.pinned.stock == .outOfStock)
        #expect(SellerChat(.answered, now: now).pinned.stock == .inStock)
    }

    @Test("The pinned product's page, which the card opens, can't add a product sold out to the cart")
    func soldOutPage() {
        var soldOut = ProductDetailChoices(.variants, product: SellerChat(.soldOut, now: now).product)
        #expect(soldOut.chosenStock == .outOfStock)
        #expect(!soldOut.canAdd)
        soldOut.add()
        #expect(!soldOut.isInCart)
        #expect(ProductDetailChoices(.variants, product: SellerChat(.answered, now: now).product).canAdd)
    }

    @Test("The product pinned over the conversation shows its photo, its name and its price, and nothing else")
    func pinned() {
        let pinned = SellerChat(.reply, now: now).pinned
        #expect(pinned.id == "p05")
        #expect(pinned.image == ImageReference(id: "p05"))
        #expect(pinned.price == Pricing(SampleShop.rupees(2_199)))
        #expect(pinned.subtitle == nil)
        #expect(pinned.originalPrice == nil)
        #expect(pinned.rating == nil)
        #expect(pinned.swatches.isEmpty)
    }

    @Test("The conversation opens with a note on paying safely, not the encryption note of a chat with a friend")
    func safetyNote() {
        let notes = SellerChat(.reply, now: now).thread.notes
        #expect(notes.count == 1)
        #expect(notes.first?.systemImage == "checkmark.shield")
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a name, a word or an amount",
          arguments: [
              (SellerChatState.firstQuestion, "appeared phase=empty", [String]()),
              (.answered, "appeared phase=loaded", []),
              (.offer, "appeared phase=loaded", ["shown state=open isFromYou=true"]),
              (.reply, "appeared phase=loaded", [
                  "shown state=countered isFromYou=true", "shown state=open isFromYou=false"
              ]),
              (.soldOut, "appeared phase=loaded", [])
          ])
    func states(state: SellerChatState, appeared: String, cards: [String]) {
        let entries = PageChecks.entries(of: NavigationStack { SellerChatPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ConversationTemplateEvents.category)
        #expect(written.first { $0.level == .notice } == Written(.notice, appeared))
        let chips = SellerChat(state, now: now).suggestions.count
        let shown = PageChecks.written(entries, in: SuggestionChipsEvents.category)
        #expect(shown.first == (chips == 0 ? nil : Written(.debug, "shown count=\(chips)")))
        #expect(!PageChecks.written(entries, in: ProductCardEvents.category).isEmpty, "the pinned product is drawn")
        let offers = PageChecks.written(entries, in: OfferCardEvents.category)
        #expect(Set(offers.map(\.message)) == Set(cards), "each offer is drawn as the kit's card")
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: SellerChatState.allCases
    )
    func draws(state: SellerChatState) throws {
        try PhoneScreen.expectDraws(SellerChatPage(state: state, now: now))
    }

    @Test("At the largest text size the seller chat still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            SellerChatPage(state: .reply, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: SellerChatPage(state: .reply, now: now)
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
