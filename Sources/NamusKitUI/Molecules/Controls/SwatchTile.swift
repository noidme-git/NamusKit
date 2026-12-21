import SwiftUI

/// One option of a swatch picker in the tile style: a larger face, such as a photo of the product in that colour, with
/// the option's name and its own price under it.
///
/// The face is a ``Swatch``'s, at a tile's side: ringed in the accent while chosen, struck through while it can't be
/// had. A tile that can't be had is dimmed as well, so it reads apart without colour. The face grows with Dynamic Type
/// as a swatch's does, up to half as large again, and the name and price wrap under it within its width, centred, as
/// many lines as they need.
///
/// It only draws: VoiceOver skips it, since the button around it reads the option's name and price, and it writes
/// nothing to the log.
///
/// - Made of: a ``Swatch`` at a tile's side, the name in the label role and a ``PriceText``, inside a ``TextMarkRoom``.
/// - Used by: ``SwatchPicker``'s tiles.
struct SwatchTile<Face: View>: View {
    /// The option's name.
    let name: Text
    /// The option's own price, where it has one.
    let price: Price?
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
                    PriceText(price, zero: .amount)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
        .frame(width: metrics.side)
        .textMarkRoom([.bottom, .horizontal])
        .opacity(SwatchTileLook.opacity(isAvailable: isAvailable, in: theme.opacities))
        .viewAccessibility(.hidden)
    }
}

/// How a swatch tile shows what it can't be had.
enum SwatchTileLook {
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
                price: Price(amount: 79_900, currencyCode: "INR"),
                side: 72,
                isSelected: true,
                isAvailable: true
            ) {
                Color.black
            }
            SwatchTile(
                name: Text(verbatim: "Blue titanium"),
                price: Price(amount: 89_900, currencyCode: "INR"),
                side: 72,
                isSelected: false,
                isAvailable: false
            ) {
                Color.blue
            }
        }
    }
}
