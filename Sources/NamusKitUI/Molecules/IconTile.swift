import SwiftUI

/// An icon's glyph on a filled circle or rounded square, as settings rows, action circles and permission screens show
/// symbols: in a tone's fill with the tone's content colour, which reads on it, so the glyph shows in every theme and
/// appearance.
///
/// ```swift
/// IconTile(Icon(systemImage: "wifi"), fill: .accent)                          // a glyph on a filled square
/// IconTile(Icon(systemImage: "bell.badge.fill"), fill: .danger, in: .circle)  // on a filled circle
/// ```
///
/// A tile is sized to its icon's text style, body when it has none, glyph and shape alike; it grows with the text up to
/// about twice its size, and its square takes the theme's small corners. The glyph takes the colour that reads on the
/// fill, whatever colouring the icon was given.
///
/// VoiceOver reads a tile as its icon: by the icon's name, as an image, or not at all for an icon without one, which is
/// decoration. It only draws, and writes nothing to the log.
///
/// - Made of: an ``Icon``'s glyph on a filled shape: a circle, a square with the theme's small corners, or the shape a
///   component gives it.
/// - Used by: ``FeatureRow``'s, ``PermissionPrompt``'s and ``PlaceRow``'s symbols, ``ReportForm``'s thanks,
///   ``ActionTile``'s symbol while it's on, ``OutcomeTemplate``'s status, ``PromotionTile``'s symbol, and an app's
///   settings rows and permission screens.
public struct IconTile: View {
    /// What a tile's shape is filled with, and so the colour of the glyph on it.
    enum Fill: Hashable {
        /// A tone's fill, with the tone's content colour for the glyph, which reads on it.
        case tone(Tone)
        /// A colour the app chose, with a glyph in white or the palette's dark text, whichever reads on it.
        case color(Color)
    }

    /// How large a tile is, and the shape it sits on.
    enum Sizing: Hashable {
        /// Sized to its icon's text style, glyph and shape alike, on a circle or a square with the theme's small
        /// corners: grown with the text up to about twice its size, the glyph stopping with it at
        /// ``IconTileMetrics/textSizes``.
        case textStyle(FillShape)
        /// `side` points wide and high on `shape`, as a component's own tokens size and shape its symbol, such as an
        /// ``ActionTile``'s: the component grows the side with the text, and the glyph follows the text in its icon's
        /// text style.
        case side(CGFloat, shape: SurfaceShape)
    }

    private let glyph: Icon.Glyph
    private let fill: Fill
    private let sizing: Sizing
    private let showsGlyph: Bool

    /// The text style the glyph and the shape are sized to: the icon's, or body when it has none.
    let textStyle: Font.TextStyle

    /// What VoiceOver hears of the tile: its icon's name, as an image, or nothing for an icon without one, which is
    /// decoration.
    let accessibility: ViewAccessibility

    /// Creates a tile of `icon`'s glyph on `shape`, in a tone's fill with the tone's content colour, which reads on it.
    ///
    /// ```swift
    /// IconTile(Icon(systemImage: "bell.badge.fill"), fill: .danger)
    /// ```
    ///
    /// - Parameters:
    ///   - icon: The icon whose glyph, text style and name the tile takes.
    ///   - fill: The tone the shape is filled with.
    ///   - shape: A circle or a rounded square; a rounded square by default.
    public init(_ icon: Icon, fill: Tone, in shape: FillShape = .roundedSquare) {
        self.init(icon, fill: .tone(fill), sizing: .textStyle(shape))
    }

    /// Creates a tile of `icon`'s glyph on `shape` filled with a colour the app chose, such as one colour for each kind
    /// of setting.
    ///
    /// The glyph is white where white reads on the colour as a mark, at 3:1, or 4.5:1 with Increase Contrast, as on
    /// most strong colours, and the palette's dark text where it doesn't, as on yellow, so it shows on whatever colour
    /// the app picks. A tone's fill, which the theme checks in every appearance, is the safer choice where one fits.
    ///
    /// - Parameters:
    ///   - icon: The icon whose glyph, text style and name the tile takes.
    ///   - fill: The colour the shape is filled with.
    ///   - shape: A circle or a rounded square; a rounded square by default.
    public init(_ icon: Icon, fill: Color, in shape: FillShape = .roundedSquare) {
        self.init(icon, fill: .color(fill), sizing: .textStyle(shape))
    }

    /// Creates a tile of `icon`'s glyph in a tone's fill, `side` points wide and high on `shape`: for a component
    /// whose own tokens size and shape its symbol, as an action tile's diameter and corners do.
    ///
    /// - Parameters:
    ///   - icon: The icon whose glyph, text style and name the tile takes.
    ///   - fill: The tone the shape is filled with.
    ///   - side: The tile's width and height, grown with the text as the component grows it.
    ///   - shape: The shape the glyph sits on.
    ///   - showsGlyph: Whether the glyph shows on the fill: not while the component shows a picture of the app's in
    ///     its place, such as an action tile's loaded logo, so none of the glyph shows through its clear parts.
    init(_ icon: Icon, fill: Tone, side: CGFloat, shape: SurfaceShape, showsGlyph: Bool = true) {
        self.init(icon, fill: .tone(fill), sizing: .side(side, shape: shape), showsGlyph: showsGlyph)
    }

    private init(_ icon: Icon, fill: Fill, sizing: Sizing, showsGlyph: Bool = true) {
        glyph = icon.glyph
        textStyle = icon.sizingTextStyle ?? IconTileMetrics.textStyle
        accessibility = icon.accessibility
        self.fill = fill
        self.sizing = sizing
        self.showsGlyph = showsGlyph
    }

    @Environment(\.resolvedTheme) private var theme

    /// The tile.
    public var body: some View {
        IconTileFace(
            glyph: glyph,
            colors: IconTileColors(fill, in: theme),
            textStyle: textStyle,
            side: sizing.side,
            shape: sizing.shape(corners: theme.corners),
            showsGlyph: showsGlyph
        )
        .font(theme.typography.font(textStyle))
        .dynamicTypeSize(sizing.textSizes)
        .viewAccessibility(accessibility)
    }
}

extension IconTile.Sizing {
    /// The side a component gave the tile; nil for one sized to its text style.
    var side: CGFloat? {
        if case .side(let side, _) = self { side } else { nil }
    }

    /// The shape the tile sits on: the component's, or a circle or a square with the theme's small corners.
    func shape(corners: Theme.Corners) -> SurfaceShape {
        switch self {
        case .textStyle(let shape): IconTileMetrics.shape(shape, corners: corners)
        case .side(_, let shape): shape
        }
    }

    /// The text sizes the glyph follows: up to ``IconTileMetrics/textSizes`` for a tile sized to its text style, so
    /// it stops with its shape; every size for one a component sizes, which stops the side itself.
    var textSizes: ClosedRange<DynamicTypeSize> {
        switch self {
        case .textStyle: IconTileMetrics.textSizes
        case .side: .xSmall ... .accessibility5
        }
    }
}

/// A tile's sizes and shapes.
enum IconTileMetrics {
    /// A tile's side, as a multiple of its text style's size: the glyph with a margin around it.
    static let sideToTextSize: CGFloat = 1.7
    /// How far a tile grows with the text: up to twice its size, as icon buttons do; its glyph stops with it at
    /// ``textSizes``.
    static let growth = DynamicTypeGrowth.twice
    /// The text style a tile whose icon has none is sized to, glyph and shape alike.
    static let textStyle = Font.TextStyle.body
    /// The text sizes a tile follows: up to the second accessibility size, about twice its default size, so a row of
    /// them stays beside its text.
    static let textSizes: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility2

    /// The side of a tile sized to `textStyle` while text is drawn at `textScale` times its default size, in whole
    /// points: grown with larger text, up to twice, and kept for smaller text.
    static func side(textStyle: Font.TextStyle, textScale: CGFloat) -> CGFloat {
        growth.scaled(Typography.pointSize(of: textStyle) * sideToTextSize, textScale: textScale)
    }

    /// The shape a tile's glyph sits on: a circle, or a square with the theme's small corners.
    static func shape(_ shape: IconTile.FillShape, corners: Theme.Corners) -> SurfaceShape {
        switch shape {
        case .circle: .circle
        case .roundedSquare: .roundedRectangle(radius: corners.small)
        }
    }
}

/// A tile's glyph on its filled shape: the side a component gave it, or the side read at the text size the tile is
/// drawn at, so the glyph and the shape grow together and stop together.
private struct IconTileFace: View {
    let glyph: Icon.Glyph
    let colors: IconTileColors<Color>
    /// The side a component gave the tile; nil to size it to the text style.
    let givenSide: CGFloat?
    let shape: SurfaceShape
    /// Whether the glyph shows on the fill.
    let showsGlyph: Bool

    @TextScale private var textScale: CGFloat
    private let textStyle: Font.TextStyle

    init(
        glyph: Icon.Glyph,
        colors: IconTileColors<Color>,
        textStyle: Font.TextStyle,
        side: CGFloat?,
        shape: SurfaceShape,
        showsGlyph: Bool
    ) {
        self.glyph = glyph
        self.colors = colors
        givenSide = side
        self.shape = shape
        self.showsGlyph = showsGlyph
        self.textStyle = textStyle
        _textScale = TextScale(relativeTo: textStyle)
    }

    var body: some View {
        let side = givenSide ?? IconTileMetrics.side(textStyle: textStyle, textScale: textScale)
        IconFace(glyph: glyph, color: colors.glyph, fitsFrame: false)
            .opacity(showsGlyph ? 1 : 0)
            .frame(width: side, height: side)
            .background {
                shape.fill(colors.fill)
            }
    }
}

#Preview("Icon tile") {
    ThemesPreview {
        IconTile(Icon(systemImage: "wifi"), fill: .accent)
        IconTile(Icon(systemImage: "bell.badge.fill"), fill: .danger, in: .circle)
    }
}
