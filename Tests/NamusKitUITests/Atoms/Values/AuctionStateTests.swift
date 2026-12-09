import Foundation
import Testing
@testable import NamusKitUI

struct AuctionStateTests {
    /// The auction's end, as a fixed instant.
    private static let end = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("An auction ends at its end date", arguments: [
        (-60.0, false),
        (-0.001, false),
        (0.0, true),
        (3_600.0, true)
    ])
    func endsAtItsDate(offset: TimeInterval, hasEnded: Bool) {
        let auction = Self.auction(standing: .leading)
        #expect(auction.hasEnded(at: Self.end.addingTimeInterval(offset)) == hasEnded)
    }

    @Test("An auction the person has won or lost has ended, whatever the clock says", arguments: [
        AuctionState.Standing.won,
        .lost
    ])
    func endsWhenDecided(standing: AuctionState.Standing) {
        #expect(Self.auction(standing: standing).hasEnded(at: Self.end.addingTimeInterval(-3_600)))
    }

    @Test("Before its end, an auction is open whether or not the person has bid", arguments: [
        nil,
        AuctionState.Standing.leading,
        .outbid
    ])
    func openBeforeItsEnd(standing: AuctionState.Standing?) {
        #expect(!Self.auction(standing: standing).hasEnded(at: Self.end.addingTimeInterval(-1)))
    }

    @Test("An auction the server closed has ended before its end date, though the person never bid")
    func endsWhenClosed() {
        let auction = AuctionState(
            currentBid: Price(amount: 12_000, currencyCode: "INR"),
            bidCount: 14,
            endDate: Self.end,
            isClosed: true,
            minimumNextBid: nil
        )
        #expect(auction.hasEnded(at: Self.end.addingTimeInterval(-3_600)))
    }

    @Test("An auction is open, with no reserve and no standing, unless the app says otherwise")
    func defaults() {
        let auction = AuctionState(currentBid: nil, bidCount: 0, endDate: Self.end, minimumNextBid: nil)
        #expect(!auction.isClosed)
        #expect(auction.reserve == nil)
        #expect(auction.standing == nil)
        #expect(!auction.hasEnded(at: Self.end.addingTimeInterval(-1)))
    }

    private static func auction(standing: AuctionState.Standing?) -> AuctionState {
        AuctionState(
            currentBid: Price(amount: 12_000, currencyCode: "INR"),
            bidCount: 14,
            endDate: end,
            reserve: .met,
            standing: standing,
            minimumNextBid: Price(amount: 12_500, currencyCode: "INR")
        )
    }
}
