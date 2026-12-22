import NamusKitCore
import SwiftUI

/// The bids placed on an auction, in the app's order, such as the newest first: who bid, in the app's words, how much
/// and when, a row each; with none yet, the app's words for that.
///
/// ```swift
/// BidHistoryList(
///     auction.bids.map { bid in
///         BidHistoryList.Bid(
///             id: bid.id,
///             bidder: bid.isMine ? Text("You") : Text(verbatim: bid.maskedName),
///             amount: bid.amount,
///             date: bid.placedAt
///         )
///     },
///     empty: Text("No bids yet")
/// )
/// ```
///
/// Each bid is a ``ListRow``: who bid as its title, then, at its trailing edge, the amount as a ``PriceText`` writes it
/// and when, as a ``TimestampText`` says how long ago, which keeps current. Who bid is the app's to say, so it decides
/// what a bidder is called, how much of a name shows, and how the person's own bids read. A line separates the rows.
/// The list holds every bid it's given and doesn't scroll itself: the screen around it does, and the app passes the
/// bids it has, such as the latest few with a way to see more. The kit runs no auction and orders nothing.
///
/// - States: bids, few or many; none yet, with the app's words.
/// - Interactions: none of its own; the screen scrolls it.
///
/// VoiceOver reads the bids as a group, each row one element: who bid, then the amount, with its currency in words,
/// then when. With none, it reads the app's words. Every part wraps at every text size, the amount and the time move
/// under who bid at the accessibility sizes, and the rows start at the leading edge, so they mirror in right-to-left
/// languages.
///
/// It writes to the log under "ui.bid-history-list", at debug, how many bids it shows as it appears and as that
/// changes, and that it went. Never an amount, who bid, or when.
///
/// Don't use it to place a bid: that's a ``BidPanel``, which this list can sit under.
///
/// - Made of: a ``ListRow`` for each bid, with a ``PriceText`` and a ``TimestampText`` in a text role, a ``Separator``
///   between the rows, and the app's words in a text role where there are none.
/// - Used by: an app's auction screens.
public struct BidHistoryList: View {
    /// One bid: who placed it, in the app's words, how much, and when.
    public struct Bid: Sendable, Equatable, Identifiable {
        /// The bid's identifier among the auction's bids. The log never writes it.
        public var id: String
        /// Who placed it, in the app's words, such as a name shown in part, or "You" for the person's own.
        public var bidder: Text
        /// How much was bid.
        public var amount: Price
        /// When it was placed.
        public var date: Date

        /// Creates a bid.
        ///
        /// - Parameters:
        ///   - id: The bid's identifier among the auction's bids.
        ///   - bidder: Who placed it, in the app's words.
        ///   - amount: How much was bid.
        ///   - date: When it was placed.
        public init(id: String, bidder: Text, amount: Price, date: Date) {
            self.id = id
            self.bidder = bidder
            self.amount = amount
            self.date = date
        }
    }

    private let bids: [Bid]
    private let empty: Text

    /// Creates the list of an auction's bids.
    ///
    /// - Parameters:
    ///   - bids: The bids, in the order they show, such as the newest first.
    ///   - empty: What shows while there are no bids, in the app's words, such as "No bids yet".
    public init(_ bids: [Bid], empty: Text) {
        self.bids = bids
        self.empty = empty
    }

    @Environment(\.resolvedTheme) private var theme

    /// The rows, or the app's words where there are none.
    public var body: some View {
        Group {
            if bids.isEmpty {
                empty
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textMarkRoom()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(bids.enumerated(), id: \.element.id) { index, bid in
                        // One view for each bid, its separator inside it, so each keeps its own identity.
                        VStack(alignment: .leading, spacing: 0) {
                            if index > 0 {
                                Separator()
                            }
                            row(bid)
                        }
                    }
                }
                .viewAccessibility(BidHistoryListLook.accessibility)
            }
        }
        .logsShowing(bids.count, as: BidHistoryListEvents.self)
    }

    /// One bid: who placed it, then how much and when, at the trailing edge, or, stacked under who placed it at the
    /// accessibility sizes, from the leading edge, as who placed it is.
    private func row(_ bid: Bid) -> some View {
        ListRow(bid.bidder, trailing: {
            VStack(alignment: theme.stacksContent ? .leading : .trailing, spacing: theme.spacing.xxSmall) {
                PriceText(bid.amount)
                TimestampText(bid.date)
                    .textRole(.caption)
            }
        })
    }
}

/// What VoiceOver hears of a list of bids.
enum BidHistoryListLook {
    /// The rows, as a group VoiceOver moves through one bid at a time.
    static let accessibility = ViewAccessibility(element: .container)
}

/// What a list of bids writes to the log, under "ui.bid-history-list": how many bids it shows, as it appears and as
/// that changes, and that it went. Never an amount, who bid, or when.
struct BidHistoryListEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.bid-history-list"

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list appeared, showing `count` bids.
    func appeared(_ count: Int) {
        log.debug("shown count=\(count)")
    }

    /// How many bids it shows changed to `count`.
    func changed(_ count: Int) {
        log.debug("changed count=\(count)")
    }

    /// The list went.
    func disappeared() {
        log.debug("disappeared")
    }
}

#Preview {
    let now = Date.now
    ThemesPreview {
        BidHistoryList(
            [
                BidHistoryList.Bid(
                    id: "2",
                    bidder: Text(verbatim: "You"),
                    amount: Price(amount: 12_500, currencyCode: "INR"),
                    date: now.addingTimeInterval(-120)
                ),
                BidHistoryList.Bid(
                    id: "1",
                    bidder: Text(verbatim: "a***h"),
                    amount: Price(amount: 12_000, currencyCode: "INR"),
                    date: now.addingTimeInterval(-3_600)
                )
            ],
            empty: Text(verbatim: "No bids yet")
        )
        BidHistoryList([], empty: Text(verbatim: "No bids yet"))
    }
    .frame(width: 360)
}
