import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// The moment the deal and auction drives draw at: fixed, so each draws the same phase each time.
    private static let dealMoment = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// Draws a ``DealCard`` whose product, words and identifier are the app's text, live with few left, then opens it
    /// through the seam its button calls, and returns what it writes.
    static func driveDealCard(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        let product = ProductSummary(
            id: appText,
            title: words,
            price: Pricing(amount: 899, currencyCode: "INR"),
            stock: .limited(remaining: 2),
            isSponsored: false
        )
        _ = Stage(
            DealCardFace(
                product: product,
                now: dealMoment,
                opening: nil,
                ends: dealMoment.addingTimeInterval(3 * 3_600),
                endedText: words,
                claim: DealCard.Claim(0.5, label: words)
            ) {}
            .frame(width: 180)
            .log(log)
        )
        DealCardLook.open(product.id, events: DealCardEvents(log: log)) {}
        return [Written(.debug, "appeared phase=almostGone"), Written(.info, "opened item=<redacted>")]
    }

    /// Draws a ``BidPanel`` whose words are the app's text, open, the person leading and the reserve not met; then
    /// chooses its second suggested bid, asks to place it, cancels, asks again and confirms, as the seams its chips,
    /// its button and its confirmation call; then the app outbids the person and meets the reserve; and returns what
    /// it writes. Placing is async, so BidPanelTests drives it through the seam a confirmed bid goes to, with a bid
    /// placed, one refused in the app's words and one that throws.
    static func driveBidPanel(_ log: Log) -> [Written] {
        let panelWords = appBidWords
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        let suggestions = [rupees(2_500), rupees(2_600)]
        let bid = HeldValue<Price?>(nil)
        let state = AuctionState(
            currentBid: rupees(2_400),
            bidCount: 3,
            endDate: dealMoment.addingTimeInterval(3_600),
            reserve: .notMet,
            standing: .leading,
            minimumNextBid: rupees(2_500)
        )
        _ = Stage(
            BidPanelFace(
                state: state,
                now: dealMoment,
                bid: bid.binding,
                suggestedBids: suggestions,
                words: panelWords
            ) { _ in nil }
            .frame(width: 360)
            .log(log)
        )
        let events = BidPanelEvents(log: log)
        BidPanelLook.suggestionSelection(suggestions, bid: bid.binding, events: events).wrappedValue =
            BidPanelLook.suggestionID(1)
        events.placeTapped()
        events.cancelled()
        events.placeTapped()
        _ = BidPanelLook.confirm(rupees(2_600), state: state, at: dealMoment, isPlacing: false, events: events)
        let quiet = Announcer { _ in }
        let english = Locale(identifier: "en")
        BidPanelLook.standingChanged(.outbid, words: panelWords, locale: english, announcer: quiet, events: events)
        BidPanelLook.reserveChanged(.met, words: panelWords, locale: english, announcer: quiet, events: events)
        return [
            Written(.debug, "appeared standing=leading reserve=notMet"),
            Written(.info, "suggestedBidChosen index=1"),
            Written(.info, "placeTapped"),
            Written(.info, "cancelled"),
            Written(.info, "placeTapped"),
            Written(.info, "confirmed"),
            Written(.debug, "standingChanged standing=outbid"),
            Written(.debug, "reserveChanged reserve=met")
        ]
    }

    /// A bid panel's words, each the app's text.
    private static var appBidWords: BidPanel.Words {
        let words = Text(verbatim: appText)
        let resource = LocalizedStringResource(stringLiteral: appText)
        return BidPanel.Words(
            currentBid: words,
            bids: { _ in words },
            standing: { _ in resource },
            reserve: { _ in resource },
            ended: words,
            maximumBid: words,
            placeBid: words
        )
    }
}
