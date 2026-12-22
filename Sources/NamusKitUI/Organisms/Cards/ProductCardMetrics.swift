import SwiftUI

/// A product card's lengths and choices where it's drawn: its tokens over the theme's, and the room its plus button
/// takes at the card's text size.
struct ProductCardMetrics: Hashable {
    /// The space between the card's lines of words.
    let spacing: CGFloat
    /// The padding around the card's words.
    let padding: CGFloat
    /// The photo's width over its height, in the grid and compact styles.
    let imageAspectRatio: CGFloat
    /// The side of a list card's square photo.
    let listImageSide: CGFloat
    /// How many of the product's colours show before the rest are counted.
    let maximumSwatches: Int
    /// The tone of the save toggle's symbol while the product is saved.
    let saveTone: Tone
    /// The side of the room the plus button takes after the price: the button's own width, as ``IconButton`` works it
    /// out at this text size, and never less than the taps it takes, ``HitArea/minimumSize``.
    let addRoom: CGFloat

    /// The metrics of a card with `tokens` in `theme`, while text is drawn at `textScale` times its default size.
    init(_ tokens: ProductCardTokens, in theme: ResolvedTheme, textScale: CGFloat) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        imageAspectRatio = Self.imageAspectRatio(tokens)
        listImageSide = TokenSafety.spacing(
            tokens.listImageSide,
            in: theme,
            standard: theme.sizes.ringDiameter(.extraLarge)
        )
        maximumSwatches = max(tokens.maximumSwatches ?? 4, 0)
        saveTone = tokens.saveTone ?? .accent
        let addButton = IconButtonMetrics(
            theme.components.iconButton,
            size: ProductCardLook.addButtonSize,
            in: theme,
            textScale: textScale
        )
        addRoom = max(addButton.diameter, HitArea.minimumSize)
    }

    /// The shape of a product's photo with `tokens`, its width over its height: the tokens' where it can be drawn, else
    /// a square. The one place it's worked out, for a product card's grid and compact styles and a ``DealCard``.
    static func imageAspectRatio(_ tokens: ProductCardTokens) -> CGFloat {
        let ratio = tokens.imageAspectRatio ?? 1
        return ratio.isFinite && ratio > 0 ? ratio : 1
    }

    /// The room a list card keeps after its words for what sits at its trailing edge: the plus button's where it
    /// `canAdd`, else the heart's taps where it `showsSave`, else none.
    func trailingRoom(showsSave: Bool, canAdd: Bool) -> CGFloat {
        if canAdd {
            addRoom
        } else if showsSave {
            HitArea.minimumSize
        } else {
            0
        }
    }
}
