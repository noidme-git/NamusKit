import SwiftUI

extension BidPanel {
    /// The app's words for what the panel shows: the kit has none of its own for an auction, but Cancel. The panel
    /// asks for the words that hold a count or a state on the main actor, as it draws.
    public struct Words: Sendable {
        /// Above the highest bid, such as "Current bid".
        let currentBid: Text
        /// The noun after the count of bids, in the form the count needs.
        let bids: @MainActor (Int) -> Text
        /// How the person stands, which VoiceOver also says as it changes.
        let standing: @MainActor (AuctionState.Standing) -> LocalizedStringResource
        /// Whether the reserve is met, which VoiceOver also says as it changes.
        let reserve: @MainActor (AuctionState.Reserve) -> LocalizedStringResource
        /// What shows once the auction has ended, in place of the time left.
        let ended: Text
        /// The field's label, and the name of the suggested bids' group.
        let maximumBid: Text
        /// The button that places the bid, and the confirmation's button.
        let placeBid: Text
        /// What the confirmation says under the amount; nil for nothing.
        let confirmation: Text?

        /// Creates the panel's words.
        ///
        /// - Parameters:
        ///   - currentBid: Above the highest bid, such as "Current bid".
        ///   - bids: The noun after the count of bids, in the form the count it's given needs, such as "bids": give it
        ///     from a key in your String Catalog that varies by plural, as ``CountText`` asks.
        ///   - standing: How the person stands, such as "You've been outbid". A resource, so VoiceOver can say it as it
        ///     changes.
        ///   - reserve: Whether the reserve is met, such as "Reserve not met"; a resource, said as it changes too.
        ///   - ended: What shows once the auction has ended, in place of the time left, such as "Auction ended".
        ///   - maximumBid: The field's label, such as "Your maximum bid".
        ///   - placeBid: The button that places the bid, and the confirmation's button, such as "Place bid".
        ///   - confirmation: What the confirmation says under the amount, such as "Bids can't be taken back"; none by
        ///     default.
        public init(
            currentBid: Text,
            bids: @escaping @MainActor (Int) -> Text,
            standing: @escaping @MainActor (AuctionState.Standing) -> LocalizedStringResource,
            reserve: @escaping @MainActor (AuctionState.Reserve) -> LocalizedStringResource,
            ended: Text,
            maximumBid: Text,
            placeBid: Text,
            confirmation: Text? = nil
        ) {
            self.currentBid = currentBid
            self.bids = bids
            self.standing = standing
            self.reserve = reserve
            self.ended = ended
            self.maximumBid = maximumBid
            self.placeBid = placeBid
            self.confirmation = confirmation
        }
    }
}
