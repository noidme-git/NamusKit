import NamusKitCore
import SwiftUI

/// What a shipment's tracking works out and says: the problem it shows, the arrival's reading, and the help button's
/// name and tap.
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

    /// The problem to show: the exception at the latest stage reached; nil when that stage has none, or before any
    /// stage is reached. An exception at an earlier stage is one the shipment has moved past.
    static func problem(in stages: [ShipmentStage]) -> Problem? {
        guard let latest = StatusTimelineLook.latest(of: stages.map(\.step)),
              let words = stages[latest.index].exception else { return nil }
        return Problem(index: latest.index, words: words)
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

/// What a shipment's tracking writes to the log, under "ui.shipment-timeline": a problem as it shows, with its stage's
/// number, and a tap on help. Never the arrival, the stages' words or the problem's.
struct ShipmentTimelineEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.shipment-timeline"

    /// Events written to `log`, under the tracking's category.
    init(log: Log) {
        self.log = log.component(Self.category)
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
    /// The space between the tracking's parts, and between the items.
    let spacing: CGFloat
    /// The side of each item's photo.
    let itemSide: CGFloat

    /// The metrics of a tracking with `tokens` in `theme`.
    init(_ tokens: ShipmentTimelineTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        itemSide = TokenSafety.spacing(tokens.itemSide, in: theme, standard: theme.sizes.controlSide(.regular))
    }
}
