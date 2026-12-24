import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation with a seller about something on sale: the questions offered before the first one, offers below
/// the price once the seller answers, answers to the seller's own price, none for a product sold out; the product
/// pinned over the conversation; what each state writes (never a name, what anyone wrote or an amount); and its
/// drawing in both directions and at the largest text size.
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

    @Test("Once the seller answers, offers below the price are offered, rounded down to a hundred, each sent at once")
    func offers() throws {
        var chat = SellerChat(.answered, now: now)
        #expect(chat.suggestions == [.offer(2_000), .offer(1_900), .offer(1_800)])
        chat.choose(1, at: now)
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.content == .offer(1_900))
        #expect(sent.isMine)
        #expect(sent.status == .pending)
        #expect(chat.suggestions.isEmpty, "while the offer waits for the seller, nothing more is offered")
    }

    @Test("While the person's offer waits nothing is suggested; the seller's own price brings answers to it")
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
              (SellerChatState.firstQuestion, "appeared phase=empty"),
              (.answered, "appeared phase=loaded"),
              (.offer, "appeared phase=loaded"),
              (.reply, "appeared phase=loaded"),
              (.soldOut, "appeared phase=loaded")
          ])
    func states(state: SellerChatState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { SellerChatPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ConversationTemplateEvents.category)
        #expect(written.first { $0.level == .notice } == Written(.notice, appeared))
        let chips = SellerChat(state, now: now).suggestions.count
        let shown = PageChecks.written(entries, in: SuggestionChipsEvents.category)
        #expect(shown.first == (chips == 0 ? nil : Written(.debug, "shown count=\(chips)")))
        #expect(!PageChecks.written(entries, in: ProductCardEvents.category).isEmpty, "the pinned product is drawn")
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
