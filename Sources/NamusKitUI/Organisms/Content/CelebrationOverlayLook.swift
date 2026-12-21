import NamusKitCore
import SwiftUI

/// How a celebration's words look, how it reads to VoiceOver, and what its actions do.
enum CelebrationOverlayLook {
    /// What asked for the second action: its button, or VoiceOver's escape.
    enum Source: Sendable, CaseIterable {
        case button
        case escape
    }

    /// The action VoiceOver's escape runs: the second.
    enum Escape: Hashable, Sendable {
        case secondary
    }

    /// The title: a few large words over a picture, in the colour of the surface under them.
    static let titleText = TextLook(.display, coloring: .inherited)

    /// The line under the title: running text, in the colour of the surface under it.
    static let messageText = TextLook(.body, coloring: .inherited)

    /// The overlay: a group whose parts keep their own elements, which VoiceOver stays inside while it shows, and
    /// whose escape runs the second action where it `canEscape`; with one action, escape goes on to the screen.
    static func accessibility(canEscape: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .container,
            traits: .isModal,
            escape: canEscape ? ViewAccessibility.ActionValue(Escape.secondary) : nil
        )
    }

    /// What VoiceOver hears of the title: its words, as a heading, where VoiceOver moves as the overlay shows.
    static func titleAccessibility(_ title: Text) -> ViewAccessibility {
        .reading(.given(title), traits: .isHeader)
    }

    /// What a tap on the first action does: writes it, then runs it.
    static func primary(_ action: BarAction, events: CelebrationOverlayEvents) {
        events.primaryTapped()
        action.perform()
    }

    /// What the second action does, asked for from `source`: writes it, then runs it.
    static func secondary(_ action: BarAction, source: Source, events: CelebrationOverlayEvents) {
        events.secondaryTapped(source: source)
        action.perform()
    }
}

/// What a celebration writes to the log, under "ui.celebration-overlay": showing, with how many faces, going, and
/// each action. Never its words or whose faces show.
struct CelebrationOverlayEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.celebration-overlay"

    /// Events written to `log`, under the overlay's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The overlay showed, with `peopleCount` faces.
    func appeared(peopleCount: Int) {
        log.notice("shown people=\(peopleCount)")
    }

    /// The overlay went.
    func disappeared() {
        log.notice("dismissed")
    }

    /// A person tapped the first action.
    func primaryTapped() {
        log.info("primaryTapped")
    }

    /// The second action was asked for from `source`.
    func secondaryTapped(source: CelebrationOverlayLook.Source) {
        log.info("secondaryTapped source=\(name: source)")
    }
}
