import NamusKitCore
import SwiftUI

/// What a category tile reads as and what its tap does.
///
/// Pure value code but ``open(events:action:)``, which writes to the log.
enum CategoryTileLook {
    /// What VoiceOver hears of the tile beyond its button and its title: selected while it's the category shown.
    static func accessibility(isSelected: Bool) -> ViewAccessibility {
        ViewAccessibility(traits: isSelected ? .isSelected : [])
    }

    /// What a tap does: writes it to `events`, then runs the app's `action`.
    static func open(events: CategoryTileEvents, action: () -> Void) {
        events.opened()
        action()
    }
}

/// What a category tile writes to the log, under "ui.category-tile": a person opening it. Never its title or its
/// picture.
struct CategoryTileEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.category-tile"

    /// Events written to `log`, under the tile's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the tile's category.
    func opened() {
        log.info("opened")
    }
}

/// A category tile's lengths and shape where it's drawn: its tokens over the theme's.
struct CategoryTileMetrics: Hashable {
    /// The space between the card's edge and its content.
    let padding: CGFloat
    /// The space between the picture and the title.
    let spacing: CGFloat
    /// The picture's width over its height: the token's where it's a real shape, else a square.
    let aspectRatio: CGFloat

    /// The metrics of a tile with `tokens` in `theme`.
    init(_ tokens: CategoryTileTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        aspectRatio = tokens.aspectRatio.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } ?? 1
    }
}
