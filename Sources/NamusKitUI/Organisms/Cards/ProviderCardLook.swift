import NamusKitCore
import SwiftUI

/// What a provider's card reads as to VoiceOver, and what its actions do.
///
/// Pure value code but ``run(_:actions:events:)``, which writes what a person chooses to the log.
enum ProviderCardLook {
    /// What VoiceOver, Voice Control or Full Keyboard Access asks of the card: one of the app's actions.
    enum Action: Hashable, Sendable {
        /// The app's action with this identifier.
        case app(MenuAction.ID)
    }

    /// What VoiceOver hears of the card: one element, its parts read together in the order they're drawn, with the
    /// app's `actions` offered by their titles, in its order.
    static func accessibility(actions: [MenuAction]) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            actions: actions.map { ViewAccessibility.NamedAction(.given($0.title), runs: Action.app($0.id)) }
        )
    }

    /// The face: left out of what VoiceOver reads, as the name beside it says who it is.
    static let faceAccessibility = ViewAccessibility.hidden

    /// The buttons of the app's actions: left out of what VoiceOver reads, as the card offers each by its title.
    static let buttonsAccessibility = ViewAccessibility.hidden

    /// Runs the app's action `action` names among `actions`, written to `events` by its place first; nothing for one
    /// the card no longer holds.
    @MainActor
    static func run(_ action: Action, actions: [MenuAction], events: ProviderCardEvents) {
        guard case .app(let id) = action, let index = actions.firstIndex(where: { $0.id == id }) else { return }
        events.actionTapped(index: index)
        actions[index].perform()
    }
}

/// What a provider's card writes to the log, under "ui.provider-card": each of the app's actions a person chooses, by
/// its place. Never the provider's name, its facts, or an action's words or identifier.
struct ProviderCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.provider-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the app's action at `index`, from 0.
    func actionTapped(index: Int) {
        log.info("actionTapped index=\(index)")
    }
}
