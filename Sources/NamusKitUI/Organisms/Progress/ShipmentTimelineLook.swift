import NamusKitCore
import SwiftUI

/// What a shipment's tracking works out and says: the problem it shows and when its banner announces it, the items'
/// keys, the arrival's reading, and the help button's name and tap.
///
/// Pure value code but ``help(events:action:)``, which writes the tap to the log.
enum ShipmentTimelineLook {
    /// A problem the carrier reported at the latest stage reached: the stage's place, from 0, and the app's words.
    struct Problem: Equatable {
        /// The stage's place, from 0.
        let index: Int
        /// The problem, in the app's words.
        let words: Text
    }

    /// What a tracking remembers of the problems it showed, to tell the one there as it appeared, which VoiceOver
    /// reads in its place, from one that arrives while it's on screen, which its banner announces: each arrival is a
    /// banner of its own, so it's newly shown, even where one showed before it.
    ///
    /// A problem is told by its stage, never by its words: SwiftUI finds some of the app's words unequal to the same
    /// words built again, such as a key with a number in it, so comparing them would announce a problem again each time
    /// the app draws it. New words at the same stage show in the same banner.
    struct ProblemArrivals: Equatable {
        /// Whether the tracking has appeared.
        private var hasAppeared = false
        /// The place of the stage whose problem it showed last, from 0; nil for none.
        private var last: Int?
        /// How many problems arrived while it was on screen.
        private var arrivals = 0

        /// Whether `problem`, about to show, arrives while the tracking is on screen: one after none, or at another
        /// stage than the one it showed last.
        func isArrival(_ problem: Problem?) -> Bool {
            guard hasAppeared, let problem else { return false }
            return problem.index != last
        }

        /// The banner that shows `problem`: 0 for the one there as the tracking appeared, then one more for each that
        /// arrived since, this one included.
        func banner(for problem: Problem?) -> Int {
            arrivals + (isArrival(problem) ? 1 : 0)
        }

        /// When the banner showing `problem` announces itself, with the app asking for `asked`: as the app asks for
        /// the one there as the tracking appeared, by default not at all, since it's read in its place; as it first
        /// shows for one that arrived since, unless the app says never.
        func announcement(for problem: Problem?, asked: BannerAnnouncement) -> BannerAnnouncement {
            guard banner(for: problem) > 0, asked != .never else { return asked }
            return .whenFirstShown
        }

        /// The tracking shows `problem`, or none: as it appears, and each time the problem's stage changes.
        mutating func shows(_ problem: Problem?) {
            if isArrival(problem) {
                arrivals += 1
            }
            hasAppeared = true
            last = problem?.index
        }
    }

    /// An item's photo, keyed by its reference's identifier and, for a photo the app gives more than once, by which
    /// time it comes: so each photo keeps its own view, and its load, as the items around it change, and never shows
    /// another's.
    struct Item: Identifiable {
        /// What keys the photo's view.
        let id: ItemKey
        /// The photo.
        let reference: ImageReference
    }

    /// What keys an item's photo: its reference's identifier, then which time it comes.
    struct ItemKey: Hashable {
        /// The identifier of the photo's reference.
        let referenceID: String
        /// Which time the photo comes among the items, from 0.
        let occurrence: Int
    }

    /// The problem to show: the exception at the latest stage reached; nil when that stage has none, or before any
    /// stage is reached. An exception at an earlier stage is one the shipment has moved past.
    static func problem(in stages: [ShipmentStage]) -> Problem? {
        guard let latest = StatusTimelineLook.latest(of: stages.map(\.step)),
              let words = stages[latest.index].exception else { return nil }
        return Problem(index: latest.index, words: words)
    }

    /// `items`, in order, each keyed as ``Item`` says.
    static func keyed(_ items: [ImageReference]) -> [Item] {
        var seen: [String: Int] = [:]
        return items.map { reference in
            let occurrence = seen[reference.id, default: 0]
            seen[reference.id] = occurrence + 1
            return Item(id: ItemKey(referenceID: reference.id, occurrence: occurrence), reference: reference)
        }
    }

    /// The symbol on the problem's banner.
    static let problemSymbol = "exclamationmark.triangle.fill"

    /// What VoiceOver hears of the arrival: a heading, so people reach the tracking from the rotor.
    static let arrivalAccessibility = ViewAccessibility(traits: .isHeader)

    /// "Need help?": the name of the button that asks for help with the shipment.
    static var helpTitle: LocalizedStringResource {
        LocalizedStringResource(
            "Need help?",
            bundle: #bundle,
            comment: """
                The button under a shipment's tracking that asks for help with it, such as with a late or failed \
                delivery, a return or a cancellation.
                """
        )
    }

    /// What a tap on help does: writes it to `events`, then runs the app's `action`.
    static func help(events: ShipmentTimelineEvents, action: () -> Void) {
        events.helpTapped()
        action()
    }
}

/// What a shipment's tracking writes to the log, under "ui.shipment-timeline": the latest stage reached as it appears,
/// a problem as it shows, with its stage's number, and a tap on help. Never the arrival, the stages' words or the
/// problem's.
struct ShipmentTimelineEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.shipment-timeline"

    /// Events written to `log`, under the tracking's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The tracking appeared with `latest` the latest stage reached, numbered from 1, with its status; nil before any
    /// stage is reached.
    func shown(latest: StatusTimelineLook.Latest?) {
        if let latest {
            log.notice("shown stage=\(latest.index + 1) status=\(name: latest.status)")
        } else {
            log.notice("shown stage=none")
        }
    }

    /// The tracking shows a problem reported at the stage numbered `stage`, from 1.
    func problemShown(stage: Int) {
        log.warning("problemShown stage=\(stage)")
    }

    /// A person tapped "Need help?".
    func helpTapped() {
        log.info("helpTapped")
    }
}

/// A shipment's tracking's lengths where it's drawn: its tokens over the theme's.
struct ShipmentTimelineMetrics: Hashable {
    /// The space between the card's edge and the parts on it.
    let padding: CGFloat
    /// The space between the tracking's parts, and between the items.
    let spacing: CGFloat
    /// The side of each item's photo.
    let itemSide: CGFloat

    /// The metrics of a tracking with `tokens` in `theme`.
    init(_ tokens: ShipmentTimelineTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        itemSide = TokenSafety.spacing(tokens.itemSide, in: theme, standard: theme.sizes.controlSide(.regular))
    }
}
