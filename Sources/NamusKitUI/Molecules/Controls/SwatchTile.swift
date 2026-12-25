import SwiftUI

/// One option of a swatch picker in the tile style: a larger face, such as a photo of the product in that colour, with
/// the option's name and its own price under it, and a discount badge where it's on sale.
///
/// The face is a ``Swatch``'s, at a tile's side: ringed in the accent while chosen, struck through while it can't be
/// had. A tile that can't be had is dimmed as well, so it reads apart without colour. The face grows with Dynamic Type
/// as a swatch's does, up to half as large again; the tile keeps the face's width until the text outgrows it, then
/// widens with the text, so the name and price under it, centred, wrap between words on as many lines as they need
/// and never break inside one.
///
/// It only draws: VoiceOver skips it, since the button around it reads the option's name and price, and it writes
/// nothing to the log.
///
/// - Made of: a ``Swatch`` at a tile's side, the name in the label role and an ``OptionPriceLine``, each with a
///   ``TextMarkGrowth`` above it, inside a ``TextMarkRoom``.
/// - Used by: ``SwatchPicker``'s tiles.
struct SwatchTile<Face: View>: View {
    /// The option's name.
    let name: Text
    /// The option's own price, where it has one, with the price it sold at where it's on sale.
    let price: OptionPrice?
    /// The face's side before Dynamic Type.
    let side: CGFloat
    let isSelected: Bool
    let isAvailable: Bool
    @ViewBuilder let face: Face

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let metrics = SwatchMetrics(
            baseSide: side,
            textScale: textScale,
            borders: theme.borders,
            spacing: theme.spacing,
            displayScale: displayScale
        )
        VStack(spacing: theme.spacing.xxSmall) {
            Swatch(tileSide: side, isSelected: isSelected, isAvailable: isAvailable) { face }
            Group {
                name
                    .textRole(.label)
                if let price {
                    OptionPriceLine(price, alignment: .center)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            // The spacing parts each from what's over it at the default size; the marks over the words grow past it.
            .textMarkGrowth(.top)
        }
        .frame(width: SwatchTileLook.width(baseSide: side, textScale: textScale, swatchSide: metrics.side))
        .textMarkRoom([.bottom, .horizontal])
        .opacity(SwatchTileLook.opacity(isAvailable: isAvailable, in: theme.opacities))
        .viewAccessibility(.hidden)
    }
}

/// How wide a swatch tile is, and how it shows what it can't be had.
enum SwatchTileLook {
    /// The width of a tile whose face is `baseSide` across at the default text size, while text is drawn at
    /// `textScale` times that size: its swatch's side, `swatchSide`, until the text outgrows the face, which stops
    /// growing at half as large again; past that, its base side grown as far as the text, so a name or a price at the
    /// largest sizes keeps whole words.
    static func width(baseSide: CGFloat, textScale: CGFloat, swatchSide: CGFloat) -> CGFloat {
        max(swatchSide, DynamicTypeGrowth.withText.scaled(baseSide, textScale: textScale))
    }

    /// The tile's opacity: whole, or the theme's disabled one while the option can't be had.
    static func opacity(isAvailable: Bool, in opacities: Theme.Opacities) -> Double {
        isAvailable ? 1 : opacities.disabled
    }
}

#Preview("Swatch tile") {
    ThemesPreview {
        HStack(alignment: .top) {
            SwatchTile(
                name: Text(verbatim: "Black"),
                price: OptionPrice(
                    price: Price(amount: 79_900, currencyCode: "INR"),
                    originalPrice: Price(amount: 88_900, currencyCode: "INR")
                ),
                side: 72,
                isSelected: true,
                isAvailable: true
            ) {
                Color.black
            }
            SwatchTile(
                name: Text(verbatim: "Blue titanium"),
                price: OptionPrice(price: Price(amount: 89_900, currencyCode: "INR"), originalPrice: nil),
                side: 72,
                isSelected: false,
                isAvailable: false
            ) {
                Color.blue
            }
        }
    }
}
