import NamusKitCore
import SwiftUI

/// When a bid can be placed, the money it's typed in, how the suggested bids choose it, how the person's standing
/// looks and is said, and how a bid is placed.
///
/// Pure value code but the functions that write to the log, announce, or run the app's `placeBid`.
enum BidPanelLook {
    /// How placing a bid came out.
    enum Placement: Sendable {
        /// The app placed it.
        case placed
        /// The app refused it, for the reason its message gives in its words.
        case refused(ValidationMessage)
        /// The app's `placeBid` threw: it couldn't ask.
        case failed
        /// The app cancelled its own placing, which isn't a failure: the panel shows nothing of it.
        case cancelled

        /// What shows under the field after it: the app's reason for a refusal, the kit's words for a failure, or
        /// nothing.
        var problem: ValidationMessage? {
            switch self {
            case .placed, .cancelled: nil
            case .refused(let reason): reason
            case .failed: ValidationMessage(KitWords.couldNotDoThat)
            }
        }
    }

    /// Whether `bid` can be placed in `state` at `now`: the auction is open, nothing is being placed, and the bid is
    /// more than nothing and, where the app gives a least next bid, at least that, in its money, compared as every
    /// price is (``Price/isHigher(than:)``). The rest of the rules are the app's, which refuses what they don't allow.
    static func canPlace(_ bid: Price?, state: AuctionState, at now: Date, isPlacing: Bool) -> Bool {
        guard !isPlacing, !state.hasEnded(at: now), let bid, bid.amount > 0 else { return false }
        guard let minimum = state.minimumNextBid else { return true }
        return bid.currencyCode == minimum.currencyCode && !minimum.isHigher(than: bid)
    }

    /// Whether the panel counts down to `state`'s end: until the app's server closes the auction or decides it, after
    /// which it shows the app's words for the end whatever its end date says.
    static func countsDown(_ state: AuctionState) -> Bool {
        !state.isClosed && state.standing != .won && state.standing != .lost
    }

    /// The money a bid is typed in: the bid's own, else the least next bid's, the highest bid's, or the first
    /// suggestion's; nil where none says, and then there's no field.
    static func currencyCode(bid: Price?, state: AuctionState, suggestions: [Price]) -> String? {
        bid?.currencyCode ?? state.minimumNextBid?.currencyCode ?? state.currentBid?.currencyCode
            ?? suggestions.first?.currencyCode
    }

    /// The amount `bid` holds, for a field that types amounts of `currencyCode`: typing sets a bid in that money, and
    /// clearing the field clears the bid.
    static func amount(of bid: Binding<Price?>, currencyCode: String) -> Binding<Decimal?> {
        Binding {
            bid.wrappedValue?.amount
        } set: { amount in
            bid.wrappedValue = amount.map { Price(amount: $0, currencyCode: currencyCode) }
        }
    }

    /// An amount as the kit writes money: the confirmation's question and a suggestion's chip.
    static func amountText(_ price: Price) -> Text {
        Text(PriceFormat.shownAmount(of: price), format: PriceFormat.shownStyle(for: price))
    }

    /// The field's prompt, the least next bid, `price`, in digits alone, as the field writes a number: its currency's
    /// symbol is beside them.
    static func promptText(_ price: Price) -> Text {
        let amount = PriceFormat.shownAmount(of: price)
        return Text(amount, format: NumberEntry.writtenStyle(of: amount, format: .currency(code: price.currencyCode)))
    }

    /// The identifier of the suggested bid at `index`, as its chip knows it.
    static func suggestionID(_ index: Int) -> String {
        "suggested-\(index)"
    }

    /// The suggested bids as chips, each titled by its amount.
    static func options(_ suggestions: [Price]) -> [FilterFacet.Option] {
        suggestions.indices.map { FilterFacet.Option(id: suggestionID($0), title: amountText(suggestions[$0])) }
    }

    /// The chip chosen among `suggestions`: the first whose amount is the `bid`, or none for a bid typed that isn't
    /// one of them. Choosing one makes it the bid, written to `events` by its place; clearing it clears the bid.
    static func suggestionSelection(
        _ suggestions: [Price],
        bid: Binding<Price?>,
        events: BidPanelEvents
    ) -> Binding<String?> {
        Binding {
            suggestions.firstIndex { $0 == bid.wrappedValue }.map(suggestionID)
        } set: { id in
            guard let id, let index = suggestions.indices.first(where: { suggestionID($0) == id }) else {
                bid.wrappedValue = nil
                return
            }
            events.suggestedBidChosen(index: index)
            bid.wrappedValue = suggestions[index]
        }
    }

    /// Whether the confirmation of the bid `confirming` holds shows: while there's one, and only while the auction
    /// `isOpen`, so the question goes as it ends; dismissing it lets the bid go.
    static func isPresented(_ confirming: Binding<Price?>, isOpen: Bool) -> Binding<Bool> {
        Binding {
            isOpen && confirming.wrappedValue != nil
        } set: { isPresented in
            if !isPresented {
                confirming.wrappedValue = nil
            }
        }
    }

    /// The tone of `standing`'s badge: success while the person leads or won, warning once they don't. The app's words
    /// say which, so it never shows by colour alone.
    static func tone(of standing: AuctionState.Standing) -> Tone {
        switch standing {
        case .leading, .won: .success
        case .outbid, .lost: .warning
        }
    }

    /// The person's standing changed to `standing`: written to `events`, and the app's `words` for it announced in
    /// `locale` through `announcer`; nothing is said once they have none.
    @MainActor
    static func standingChanged(
        _ standing: AuctionState.Standing?,
        words: BidPanel.Words,
        locale: Locale,
        announcer: Announcer,
        events: BidPanelEvents
    ) {
        events.standingChanged(standing)
        guard let standing else { return }
        announcer.announce(words.standing(standing), in: locale)
    }

    /// The reserve changed to `reserve`: written to `events`, and the app's `words` for it announced in `locale`
    /// through `announcer`.
    @MainActor
    static func reserveChanged(
        _ reserve: AuctionState.Reserve,
        words: BidPanel.Words,
        locale: Locale,
        announcer: Announcer,
        events: BidPanelEvents
    ) {
        events.reserveChanged(reserve)
        announcer.announce(words.reserve(reserve), in: locale)
    }

    /// What confirming `bid` in `state` at `now` does: writes it to `events` and gives the bid to place, while it can
    /// still be placed; nil, and nothing written, once the auction has ended or while a bid is being placed.
    static func confirm(
        _ bid: Price,
        state: AuctionState,
        at now: Date,
        isPlacing: Bool,
        events: BidPanelEvents
    ) -> Price? {
        guard canPlace(bid, state: state, at: now, isPlacing: isPlacing) else { return nil }
        events.confirmed()
        return bid
    }

    /// Places `bid` through the app's `placeBid`, and how it came out, writing it to `events`: a bid placed, one the
    /// app refused with the kind of problem, or one that threw with the error's summary; a placing the app cancelled
    /// writes nothing (``AwaitedWork/wasCancelled(_:)``).
    @MainActor
    static func place(
        _ bid: Price,
        events: BidPanelEvents,
        placeBid: @MainActor (Price) async throws -> ValidationMessage?
    ) async -> Placement {
        do {
            if let refusal = try await placeBid(bid) {
                events.refused(refusal.reason)
                return .refused(refusal)
            }
            events.placed()
            return .placed
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            events.placeFailed(error)
            return .failed
        }
    }

    /// What VoiceOver hears of the panel's summary: each part an element of its own, read before Place bid.
    static let summaryAccessibility = ViewAccessibility(element: .container, sortPriority: 1)

    /// What VoiceOver hears of the suggested bids and the field: a group, each part an element of its own.
    static let chooserAccessibility = ViewAccessibility(element: .container)
}

/// What a bid panel writes to the log, under "ui.bid-panel": what a person does with a bid, how they stand, the
/// reserve, a refusal's reason and a failure. Never an amount, a bid or any of the app's words.
struct BidPanelEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.bid-panel"

    /// Events written to `log`, under the panel's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the suggested bid at `index`, from 0.
    func suggestedBidChosen(index: Int) {
        log.info("suggestedBidChosen index=\(index)")
    }

    /// A person tapped Place bid, which asks them to confirm.
    func placeTapped() {
        log.info("placeTapped")
    }

    /// A person confirmed the bid.
    func confirmed() {
        log.info("confirmed")
    }

    /// A person cancelled the confirmation.
    func cancelled() {
        log.info("cancelled")
    }

    /// The app's `placeBid` placed the bid.
    func placed() {
        log.info("placed")
    }

    /// The app's `placeBid` threw `error`.
    func placeFailed(_ error: any Error) {
        log.error("placeFailed error=\(error)")
    }

    /// The app refused the bid, for `reason`.
    func refused(_ reason: ValidationMessage.Reason) {
        log.warning("refused reason=\(name: reason)")
    }

    /// The panel appeared, the person standing as `standing` says, or `none` where they haven't bid, and the reserve
    /// as `reserve` says, where there's one.
    func appeared(standing: AuctionState.Standing?, reserve: AuctionState.Reserve?) {
        switch (standing, reserve) {
        case let (standing?, reserve?): log.debug("appeared standing=\(name: standing) reserve=\(name: reserve)")
        case let (standing?, nil): log.debug("appeared standing=\(name: standing)")
        case let (nil, reserve?): log.debug("appeared standing=none reserve=\(name: reserve)")
        case (nil, nil): log.debug("appeared standing=none")
        }
    }

    /// The person's standing changed to `standing`, or to none.
    func standingChanged(_ standing: AuctionState.Standing?) {
        if let standing {
            log.debug("standingChanged standing=\(name: standing)")
        } else {
            log.debug("standingChanged standing=none")
        }
    }

    /// The reserve changed to `reserve`.
    func reserveChanged(_ reserve: AuctionState.Reserve) {
        log.debug("reserveChanged reserve=\(name: reserve)")
    }
}
