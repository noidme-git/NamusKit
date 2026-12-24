import NamusKitCore
import SwiftUI

/// Where a deal stands at a moment: the phase its card draws.
package enum DealCardPhase: String, Sendable, Hashable, CaseIterable {
    /// Before the deal's start.
    case upcoming
    /// Open, with more than a few left.
    case live
    /// Open, with only a few left, as the app's stock says.
    case almostGone
    /// Open, with nothing left to have, or not had where the person is.
    case soldOut
    /// Past the deal's end.
    case ended
}

/// The phase a deal's card is in, what each phase shows, and what its tap does.
///
/// Pure value code but ``open(_:events:onOpen:)``, which writes what a person does to the log.
package enum DealCardLook {
    /// What the card's time counts down to.
    enum CountdownTarget: Hashable {
        /// The deal's start, with the app's words before it.
        case toStart
        /// The deal's end, the app's words for it once it has passed.
        case toEnd
    }

    /// The phase of a deal at `now` that opens at `opens`, where it doesn't now, ends at `ends`, with `stock`: ended at
    /// its end, whatever is left; sold out once nothing is; upcoming before its start; almost gone while the stock is
    /// limited; live otherwise.
    package static func phase(at now: Date, opens: Date?, ends: Date, stock: StockStatus) -> DealCardPhase {
        if now >= ends {
            return .ended
        }
        let stock = stock.resolved
        if !stock.isAvailable {
            return .soldOut
        }
        if let opens, now < opens {
            return .upcoming
        }
        if case .limited = stock {
            return .almostGone
        }
        return .live
    }

    /// What the card's time counts down to in `phase`: the start before it, the end once it's open or over, and
    /// nothing once there's nothing left to hurry for.
    static func countdown(in phase: DealCardPhase) -> CountdownTarget? {
        switch phase {
        case .upcoming: .toStart
        case .live, .almostGone, .ended: .toEnd
        case .soldOut: nil
        }
    }

    /// Whether the share claimed shows in `phase`: once the deal has opened.
    static func showsClaim(in phase: DealCardPhase) -> Bool {
        phase != .upcoming
    }

    /// Whether the stock shows in `phase`: while few are left, how many; once none are, that none are.
    static func showsStock(in phase: DealCardPhase) -> Bool {
        phase == .almostGone || phase == .soldOut
    }

    /// The moments a deal that opens at `opens` and ends at `ends` changes phase, which its card draws again at.
    static func schedule(opens: Date?, ends: Date) -> MomentSchedule {
        MomentSchedule([opens, ends].compactMap(\.self))
    }

    /// The share claimed as drawn: kept from 0 to 1, and rounded down to a whole percent, so the bar and its words say
    /// "100%" only once all of it is claimed, as VoiceOver reads the gauge.
    static func shownShare(_ share: Double) -> Double {
        guard share.isFinite else { return 0 }
        return (min(max(share, 0), 1) * 100).rounded(.down) / 100
    }

    /// The photo: left out of what VoiceOver reads of the card, as its name says what it is.
    static let photoAccessibility = ViewAccessibility.hidden

    /// The time to the deal's start: read by the app's words for the wait, such as "Starts in", in place of a
    /// countdown's "Time left", with the time as its value.
    static func startAccessibility(_ label: Text) -> ViewAccessibility {
        ViewAccessibility(label: .words(.given(label)))
    }

    /// What a tap on the card does: writes it to `events`, with the product's identifier redacted, then runs `onOpen`.
    static func open(_ id: String, events: DealCardEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }
}

/// What a deal's card writes to the log, under "ui.deal-card": a person opening it, with the product's identifier
/// redacted, and its phase. Never the product's name, its price, the time or the share claimed.
struct DealCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.deal-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the deal of the product `id`.
    func opened(id: String) {
        log.info("opened item=\(redacted: id)")
    }

    /// The card appeared, showing the deal in `phase`.
    func appeared(_ phase: DealCardPhase) {
        log.debug("appeared phase=\(public: phase.rawValue)")
    }

    /// The deal's phase changed to `phase` while the card shows.
    func phaseChanged(_ phase: DealCardPhase) {
        log.debug("phaseChanged phase=\(public: phase.rawValue)")
    }
}
