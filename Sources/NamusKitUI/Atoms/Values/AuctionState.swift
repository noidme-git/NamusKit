import Foundation

/// Where an auction stands, as the app's server says: the bid to beat, when it ends, whether it's closed, and how the
/// person is doing.
///
/// The kit runs no auction: increments, proxy bids and closing-time extensions are the app's. Views show this state
/// and hand a bid to the app's own action. Whether bidding is over is the server's word: the end date tells the views
/// when to stop counting down, but an auction the server closed is over whatever the phone's clock says.
///
/// ```swift
/// AuctionState(
///     currentBid: Price(amount: 12_000, currencyCode: "INR"),
///     bidCount: 14,
///     endDate: closing,
///     reserve: .notMet,
///     standing: .outbid,
///     minimumNextBid: Price(amount: 12_500, currencyCode: "INR")
/// )
/// ```
public struct AuctionState: Sendable, Hashable {
    /// Whether the highest bid has reached the least price the seller will accept.
    public enum Reserve: Sendable, Hashable, CaseIterable {
        /// Not yet: the item won't sell at the current bid.
        case notMet
        /// Reached: the item sells to the highest bid.
        case met
    }

    /// How the person viewing is doing, once they've bid.
    public enum Standing: Sendable, Hashable, CaseIterable {
        /// Their bid is the highest.
        case leading
        /// Someone bid more.
        case outbid
        /// The auction ended with their bid the highest.
        case won
        /// The auction ended with someone else's bid the highest.
        case lost
    }

    /// The highest bid; nil before the first.
    public var currentBid: Price?
    /// How many bids there have been.
    public var bidCount: Int
    /// When the auction ends, as the app's server last said.
    public var endDate: Date
    /// Whether the app's server has closed the auction to bids, at its end or early.
    public var isClosed: Bool
    /// Whether the reserve is met; nil when the auction has none.
    public var reserve: Reserve?
    /// How the person viewing is doing; nil when they haven't bid.
    public var standing: Standing?
    /// The least the next bid may be; nil when there's no least bid to show.
    public var minimumNextBid: Price?

    /// Creates an auction's state.
    ///
    /// - Parameters:
    ///   - currentBid: The highest bid; nil before the first.
    ///   - bidCount: How many bids there have been.
    ///   - endDate: When the auction ends.
    ///   - isClosed: Whether the server has closed it to bids; false, the default, while it's open.
    ///   - reserve: Whether the reserve is met; nil, the default, when there's none.
    ///   - standing: How the person viewing is doing; nil, the default, when they haven't bid.
    ///   - minimumNextBid: The least the next bid may be; nil when there's none to show.
    public init(
        currentBid: Price?,
        bidCount: Int,
        endDate: Date,
        isClosed: Bool = false,
        reserve: Reserve? = nil,
        standing: Standing? = nil,
        minimumNextBid: Price?
    ) {
        self.currentBid = currentBid
        self.bidCount = bidCount
        self.endDate = endDate
        self.isClosed = isClosed
        self.reserve = reserve
        self.standing = standing
        self.minimumNextBid = minimumNextBid
    }

    /// Whether the auction has ended at `date`: the server has closed it, its end has passed, or the person has won or
    /// lost it.
    ///
    /// - Parameter date: The time to check at, from the app's clock.
    public func hasEnded(at date: Date) -> Bool {
        guard !isClosed else { return true }
        return switch standing {
        case .won, .lost: true
        case .leading, .outbid, nil: date >= endDate
        }
    }
}
