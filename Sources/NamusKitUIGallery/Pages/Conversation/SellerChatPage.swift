import Foundation
import NamusKitUI
import SwiftUI

/// The states a conversation with a seller about something on sale is shown in: before the first question; once the
/// seller answers; with the person's offer waiting; with the seller's counteroffer; and with the product sold out.
enum SellerChatState: PageState {
    case firstQuestion
    case answered
    case offer
    case reply
    case soldOut

    static let gallery = SellerChatState.reply
}

/// What a suggestion in a seller chat does: puts its words in the field, for the person to send as they are or change
/// first, or offers a price at once.
enum SellerSuggestion: Equatable {
    /// Words for the field.
    case words(String)
    /// A price the person offers, in rupees.
    case offer(Decimal)
}

/// A conversation with a seller about one product, as its page keeps it: the conversation, the product it's about,
/// and what to suggest next. Before anything is written it suggests questions; once the seller answers, offers below
/// the price, while the person has made none and the product is still for sale; once the seller counters with an
/// amount after the person last wrote, while it's open, answers to it. Every change, and every answer from an offer's
/// card, goes through the conversation's ``ChatThread``, which keeps the offers by their steps.
struct SellerChat: Equatable {
    /// The questions suggested before the first one.
    static let questions = ["Is this still available?", "Is the price final?", "Can you send more photos?"]
    /// The answers suggested to the seller's own price.
    static let answers = ["Deal!", "Can you post it today?", "No, thanks"]
    /// Each offer, in per cent of the price, before it's rounded down to a hundred rupees.
    static let offerShares = [95, 90, 85]

    /// The conversation with the seller.
    var thread: ChatThread
    /// The product it's about.
    let product: SampleProduct

    /// The conversation in `state`, at `now`, opening with a note on paying safely.
    init(_ state: SellerChatState, now: Date) {
        var product = SampleShop.sellerProduct
        if state == .soldOut {
            product.stock = .outOfStock
        }
        self.product = product
        let chat = SampleChat(party: .person(SampleShop.seller), messages: SampleShop.sellerMessages(state, now: now))
        thread = ChatThread(chat)
        let safety = "Pay only in the app, and never share a code someone sends you"
        thread.notes = [ChatNote(words: safety, systemImage: "checkmark.shield")]
    }

    /// Who sells it.
    var seller: SampleContact {
        thread.contact(SampleShop.seller.id)
    }

    /// The amount the seller's open offer names, where they named it after the person last wrote; nil otherwise.
    var sellerPrice: Decimal? {
        let messages = thread.messages
        guard let index = messages.lastIndex(where: { !$0.isMine && thread.offer(of: $0)?.state == .open }),
              index > messages.lastIndex(where: \.isMine) ?? -1 else { return nil }
        return thread.offer(of: messages[index])?.price.amount
    }

    /// What to suggest now: questions before anything is written; answers to the seller's open offer; offers once the
    /// seller answers, while the person has made none; nothing while the person waits, or once the product is gone.
    var suggestions: [SellerSuggestion] {
        let messages = thread.messages
        guard !messages.isEmpty else { return Self.questions.map(SellerSuggestion.words) }
        guard product.stock.isAvailable else { return [] }
        if sellerPrice != nil {
            return Self.answers.map(SellerSuggestion.words)
        }
        let hasOffered = messages.contains { $0.isMine && thread.offer(of: $0) != nil }
        let sellerAnswered = messages.contains { !$0.isMine }
        return sellerAnswered && !hasOffered ? offers : []
    }

    /// The offers below the price: each share of it, rounded down to a hundred rupees.
    private var offers: [SellerSuggestion] {
        let price = NSDecimalNumber(decimal: product.price).intValue
        return Self.offerShares.map { share in .offer(Decimal(price * share / 100 / 100 * 100)) }
    }

    /// The product as the card pinned over the conversation shows it: its photo, its name, its price, and whether
    /// it's still for sale.
    var pinned: ProductSummary {
        ProductSummary(
            id: product.id,
            title: Text(verbatim: product.name),
            image: ImageReference(id: product.id),
            price: Pricing(SampleShop.rupees(product.price)),
            stock: product.stock,
            isSponsored: false
        )
    }

    /// Does what the suggestion at `index` asks, at `date`: fills the field, or makes the offer.
    mutating func choose(_ index: Int, at date: Date) {
        let suggestions = suggestions
        guard suggestions.indices.contains(index) else { return }
        switch suggestions[index] {
        case .words(let words):
            thread.draft = words
        case .offer(let amount):
            thread.perform(.makeOffer(amount), at: date)
        }
    }
}

/// A conversation with a seller about something they sell: the product pinned over it, opening its page; the seller
/// in the navigation bar; suggestions over the composer, which put a question or an answer in the field, or make an
/// offer at once; each offer in its bubble as the kit's card, whose answers go at once, and whose Counter asks for
/// the amount first; and, before the first question, an invitation to ask one.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, a ``ProductCard`` in the list style pinned in the banners,
/// ``SuggestionChips`` over the composer, and an ``EmptyState``; the screen draws each offer as an ``OfferCard`` and
/// asks for a counter's amount with ``SwiftUI/View/offerEntry(isPresented:step:currencyCode:suggested:onSend:)``.
struct SellerChatPage: View {
    @State private var chat: SellerChat
    /// Whether the person opened the pinned product's page.
    @State private var showsProduct = false

    @Environment(\.locale) private var locale

    /// The conversation in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: SellerChatState, now: Date = .now) {
        _chat = State(initialValue: SellerChat(state, now: now))
    }

    var body: some View {
        let seller = chat.seller
        ChatScreen(thread: $chat.thread) {
            PersonTitle(seller.title, image: seller.photo, colorSeed: seller.id, presence: seller.presence)
        } banners: {
            ProductCard(chat.pinned) { showsProduct = true }
                .productCardStyle(.list)
        } accessory: {
            let suggestions = chat.suggestions
            if !suggestions.isEmpty {
                SuggestionChips(suggestions.map { Text(verbatim: words(of: $0)) }) { index in
                    chat.choose(index, at: .now)
                }
            }
        } empty: {
            EmptyState(
                Text(verbatim: "Ask \(seller.title) about it"),
                systemImage: "bubble.left.and.text.bubble.right",
                description: Text(verbatim: "Write your question, or start with one of the suggestions.")
            )
        }
        .navigationTitle(Text(verbatim: seller.title))
        .toolbarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsProduct) {
            ProductDetailPage(state: .variants, product: chat.product)
        }
    }

    /// What a suggestion's chip says: its words, or the offer, in the reader's money.
    private func words(of suggestion: SellerSuggestion) -> String {
        switch suggestion {
        case .words(let words): words
        case .offer(let amount): "Offer \(SampleShop.money(amount, in: locale))"
        }
    }
}

#Preview("Seller chat") {
    PagePreview(.sellerChat) { (state: SellerChatState) in
        SellerChatPage(state: state)
    }
}
