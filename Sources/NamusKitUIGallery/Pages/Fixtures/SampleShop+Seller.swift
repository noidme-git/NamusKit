import Foundation
import NamusKitUI

/// Someone selling something of their own through the shop, and what they and a buyer write about it.
extension SampleShop {
    /// The seller a buyer writes to before buying: a person, not the shop.
    static let seller = SampleContact(
        id: "s301", name: "Ritu", about: "Clothes I've outgrown, kept with care", presence: .recentlyActive
    )

    /// The product the seller sells: the denim jacket.
    static var sellerProduct: SampleProduct {
        product("p05")
    }

    /// What the buyer and the seller wrote by `now`, as far as `state` goes: nothing yet; a question and the seller's
    /// answer; the buyer's offer under it; the seller's counteroffer and why; or the jacket gone.
    static func sellerMessages(_ state: SellerChatState, now: Date) -> [SampleMessage] {
        func item(_ id: String, _ author: String?, minutesAgo: Int, _ content: SampleMessageContent) -> SampleMessage {
            SampleMessage(
                id: id,
                author: author,
                date: now.addingTimeInterval(TimeInterval(-minutesAgo * 60)),
                content: content,
                status: author == nil ? .read : nil
            )
        }
        let question = item("s1", nil, minutesAgo: 40, .text("Hi! Is this still available?"))
        let answer = item("s2", seller.id, minutesAgo: 32, .text("Yes, it is. Worn twice, no marks anywhere."))
        let offer = item("s3", nil, minutesAgo: 20, .offer(SampleOfferStep(offer: "s3", .make, amount: 2_000)))
        switch state {
        case .firstQuestion:
            return []
        case .answered:
            return [question, answer]
        case .offer:
            var waiting = offer
            waiting.status = .delivered
            return [question, answer, waiting]
        case .reply:
            return [
                question, answer, offer,
                item("s4", seller.id, minutesAgo: 6, .offer(SampleOfferStep(offer: "s3", .counter, amount: 2_100))),
                item("s5", seller.id, minutesAgo: 6, .text("I can do this. It came with a spare button too."))
            ]
        case .soldOut:
            return [question, item("s2", seller.id, minutesAgo: 32, .text("Sorry, it went this morning."))]
        }
    }
}
