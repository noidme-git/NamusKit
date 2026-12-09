import SwiftUI

/// Values that change how icon buttons look: their width at each control size, how much of it the symbol fills, the
/// symbol's weight, and their shape. ``IconButton`` draws with them.
///
/// Every value is optional: nil, or a size missing from ``diameters``, keeps the theme's own, worked out where the
/// button is drawn. Widths are in points at the regular density and the default text size: the theme's density
/// scales them onto the 2-point grid, at least 2 points, and the button still grows with Dynamic Type, as the theme's
/// own sizes do.
///
/// ```swift
/// Toolbar()
///     .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40], shape: .roundedRectangle))
/// ```
///
/// The button's colours come from its style, in the theme's tones, so the theme's checks cover them
/// (``Theme/verify(overrides:)``). Whatever the values, it takes taps over at least ``HitArea/minimumSize``, and its
/// edge and surface follow the theme's accessibility rules.
public struct IconButtonTokens: Sendable, Hashable {
    /// The button's width at each control size it sets; a size left out keeps the theme's (36 points at the regular
    /// size, from 24 at mini to 52 at extra large).
    public var diameters: [ControlSize: CGFloat]
    /// The symbol's size as a share of the button's width, from 0 to 1. Nil: a little under half, 0.45.
    public var symbolScale: CGFloat?
    /// The role whose weight the symbol takes from the theme's type. Nil: ``TextRole/label``, semibold.
    public var textRole: TextRole?
    /// The button's shape: a circle, or a square with the theme's medium corners. Nil: the theme's shape for
    /// controls (``Theme/Corners/controls``), a circle where it's a capsule.
    public var shape: Theme.ControlShape?

    /// Creates icon button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - diameters: The button's width at the control sizes it sets, in points at the regular density and text
    ///     size; the sizes left out keep the theme's.
    ///   - symbolScale: The symbol's size as a share of the button's width, from 0 to 1.
    ///   - textRole: The role whose weight the symbol takes.
    ///   - shape: The button's shape.
    public init(
        diameters: [ControlSize: CGFloat] = [:],
        symbolScale: CGFloat? = nil,
        textRole: TextRole? = nil,
        shape: Theme.ControlShape? = nil
    ) {
        self.diameters = diameters
        self.symbolScale = symbolScale
        self.textRole = textRole
        self.shape = shape
    }

    /// These tokens with each value `overrides` sets in place of this one, width by width for each control size.
    func overridden(by overrides: IconButtonTokens) -> IconButtonTokens {
        IconButtonTokens(
            diameters: diameters.merging(overrides.diameters) { _, nearer in nearer },
            symbolScale: overrides.symbolScale ?? symbolScale,
            textRole: overrides.textRole ?? textRole,
            shape: overrides.shape ?? shape
        )
    }
}

/// An icon button's size, symbol and shape where it's drawn: its tokens over the theme's standard values, at the
/// density and text size there, with the token floors applied last: a width is never below 2 points, on the 2-point
/// grid, before Dynamic Type.
struct IconButtonMetrics: Hashable {
    /// How far the button grows with Dynamic Type: with the text, up to twice its size.
    static let growth = DynamicTypeGrowth.twice

    /// The button's width at each control size, at the regular density, before Dynamic Type: 36 points at the regular
    /// size, from 24 at mini to 52 at extra large.
    static let standardDiameters = ControlSizeValues<CGFloat> { size in
        switch size {
        case .mini: 24
        case .small: 30
        case .large: 44
        case .extraLarge: 52
        default: 36
        }
    }

    /// The symbol's standard size as a share of the button's width: a little under half, so the symbol has room
    /// around it on every surface, as the system's icon buttons do.
    static let symbolScale: CGFloat = 0.45

    /// The button's width, which is also its height.
    let diameter: CGFloat
    /// The symbol's look: a fixed size, in its role's weight, in the colour the button gives it.
    let symbol: TextLook
    /// The button's shape.
    let shape: SurfaceShape

    /// The metrics of an icon button of `size` with `tokens` in `theme`, while text is drawn at `textScale` times its
    /// default size.
    init(_ tokens: IconButtonTokens, size: ControlSize, in theme: ResolvedTheme, textScale: CGFloat) {
        let width = tokens.diameters[size] ?? Self.standardDiameters[size]
        let atDensity = Spacing.onGrid(TokenSafety.length(width) * theme.density.scale)
        diameter = Self.growth.scaled(atDensity, textScale: textScale)
        let share = TokenSafety.share(tokens.symbolScale ?? Self.symbolScale)
        symbol = TextLook(tokens.textRole ?? .label, pointSize: (diameter * share).rounded(), coloring: .inherited)
        shape = (tokens.shape ?? theme.corners.controls) == .capsule
            ? .circle
            : .roundedRectangle(radius: theme.corners.medium)
    }
}
