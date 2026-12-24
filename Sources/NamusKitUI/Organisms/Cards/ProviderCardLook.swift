import NamusKitCore
import SwiftUI

/// What a provider's card reads as to VoiceOver, and what its actions do.
///
/// Pure value code but ``run(_:actions:events:)`` and ``explain(_:among:log:onExplain:)``, which write what a person
/// chooses to the log.
enum ProviderCardLook {
    /// What VoiceOver, Voice Control or Full Keyboard Access asks of the card: to explain what was checked, or one of
    /// the app's actions.
    enum Action: Hashable, Sendable {
        /// Explain the kind checked with this identifier.
        case explain(VerificationKind.ID)
        /// The app's action with this identifier.
        case app(MenuAction.ID)
    }

    /// What VoiceOver hears of the card: one element, its parts read together in the order they're drawn, offering an
    /// explanation of each kind in `explaining` by the kind's words, then the app's `actions` by their titles, each in
    /// its order. Explaining nothing, the default, for a card whose app doesn't explain what was checked.
    static func accessibility(actions: [MenuAction], explaining: [VerificationKind] = []) -> ViewAccessibility {
        let explain = explaining.map { kind in
            ViewAccessibility.NamedAction(.given(kind.badgeTitle), runs: Action.explain(kind.id))
        }
        let app = actions.map { ViewAccessibility.NamedAction(.given($0.title), runs: Action.app($0.id)) }
        return ViewAccessibility(element: .combined, actions: explain + app)
    }

    /// The face: left out of what VoiceOver reads, as the name beside it says who it is.
    static let faceAccessibility = ViewAccessibility.hidden

    /// The buttons of the app's actions: left out of what VoiceOver reads, as the card offers each by its title.
    static let buttonsAccessibility = ViewAccessibility.hidden

    /// Runs the app's action `action` names among `actions`, written to `events` by its place first; nothing for one
    /// the card no longer holds.
    @MainActor
    static func run(_ action: Action, actions: [MenuAction], events: ProviderCardEvents) {
        guard case .app(let id) = action else { return }
        actions.run(id) { events.actionTapped(index: $0) }
    }

    /// Explains the kind with identifier `id` among `kinds`, as its badge's tap does: written to `log` under the
    /// badge's category, then `onExplain` with the kind; nothing for a kind the card no longer shows.
    @MainActor
    static func explain(
        _ id: VerificationKind.ID,
        among kinds: [VerificationKind],
        log: Log,
        onExplain: (VerificationKind) -> Void
    ) {
        guard let kind = kinds.first(where: { $0.id == id }) else { return }
        VerificationBadge.explain(kind, log: log) { onExplain(kind) }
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
