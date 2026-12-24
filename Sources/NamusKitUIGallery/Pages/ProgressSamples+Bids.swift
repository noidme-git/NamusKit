import NamusKitUI
import SwiftUI

/// What the sample of an auction's bids shows: three bids, the person's own the newest.
extension ProgressSampleView {
    /// The moment the sample's bids are placed before: 4 Dec 2026, in the morning.
    private static let bidsMoment = Date(timeIntervalSince1970: 1_796_371_200)

    /// The person's bid, two minutes before the moment, over two others', the oldest five hours before.
    static let bids = [
        BidHistoryList.Bid(
            id: "bid-3",
            bidder: Text(verbatim: "You"),
            amount: Price(amount: 12_500, currencyCode: "INR"),
            date: bidsMoment.addingTimeInterval(-120)
        ),
        BidHistoryList.Bid(
            id: "bid-2",
            bidder: Text(verbatim: "a***h"),
            amount: Price(amount: 12_000, currencyCode: "INR"),
            date: bidsMoment.addingTimeInterval(-2_400)
        ),
        BidHistoryList.Bid(
            id: "bid-1",
            bidder: Text(verbatim: "r***i"),
            amount: Price(amount: 11_000, currencyCode: "INR"),
            date: bidsMoment.addingTimeInterval(-18_000)
        )
    ]
}
