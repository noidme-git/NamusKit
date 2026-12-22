import SwiftUI

/// One colour or pattern something comes in, as a choice in a picker.
///
/// The swatch draws the colour, or the face, it's given, in the shape of the theme's square controls: a circle where
/// controls are capsules. An edge in the palette's outline colour keeps a white swatch visible on a white screen.
/// Selected, a ring in the accent's colour surrounds it, with a gap, so selection shows by shape as well as colour; the
/// ring's room is kept either way, so selecting one doesn't move the others. Unavailable, such as sold out in that
/// colour, it's struck through, with a halo that keeps the line visible on any colour. Disabled, as `.disabled(true)`
/// makes it, it fades. Its colour's size follows the control size and the theme's density, 28 points across at the
/// regular ones; it grows with Dynamic Type, up to half as large again, and takes taps over at least
/// ``HitArea/minimumSize`` when it's a button's label.
///
/// ```swift
/// Button { colour = option } label: {
///     Swatch(option.color, isSelected: colour == option, isAvailable: option.inStock)
/// }
/// .accessibilityLabel(option.name)
/// .accessibilityAddTraits(colour == option ? .isSelected : [])
///
/// Swatch(isSelected: pattern == chosen) {
///     pattern.image.resizable().scaledToFill()
/// }
/// ```
///
/// It never loads anything: a pattern's image arrives already loaded, from the view that loads images through the
/// app's ``ImageLoader``, so a picker shows a pattern's loading and failure its own way. Its face only draws, and never
/// takes a tap, even one with a control of its own: every tap on the swatch is the button's around it. Don't use it as
/// a control by itself; put it in a `Button`, which names the colour and takes the tap.
///
/// VoiceOver skips the swatch: the control around it names the colour and says whether it's selected or unavailable.
/// It only draws, and writes nothing to the log; the picker around it writes the choice.
///
/// - Made of: the theme's square-control shape, with a ring, an edge and a strike in the palette's colours.
/// - Used by: ``ProductCard``, ``SwatchPicker`` and its tiles, and an app's own colour and pattern marks.
public struct Swatch<Face: View>: View {
    private let face: Face
    private let isSelected: Bool
    private let isAvailable: Bool
    /// The face's side before Dynamic Type, for a tile's larger face; nil for a swatch, sized as a small control.
    private var tileSide: CGFloat?

    /// Creates a swatch that shows `face`, such as a pattern's image, filling the swatch's shape.
    ///
    /// - Parameters:
    ///   - isSelected: Whether it's the chosen one: ringed in the accent.
    ///   - isAvailable: Whether it can be chosen now; struck through when it can't.
    ///   - face: What the swatch shows, already loaded. It's framed to the swatch's size and clipped to its shape, so
    ///     an image should be resizable and fill.
    public init(isSelected: Bool = false, isAvailable: Bool = true, @ViewBuilder face: () -> Face) {
        self.face = face()
        self.isSelected = isSelected
        self.isAvailable = isAvailable
    }

    /// Creates a tile's face: `face` `tileSide` points across before Dynamic Type, in the theme's medium corners rather
    /// than a small control's shape, with the swatch's ring, edge and strike.
    init(tileSide: CGFloat, isSelected: Bool, isAvailable: Bool, @ViewBuilder face: () -> Face) {
        self.init(isSelected: isSelected, isAvailable: isAvailable, face: face)
        self.tileSide = tileSide
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .body) private var textScale

    /// The swatch.
    public var body: some View {
        let metrics = SwatchMetrics(
            baseSide: tileSide ?? theme.sizes.controlSide(controlSize),
            textScale: textScale,
            borders: theme.borders,
            spacing: theme.spacing,
            displayScale: displayScale
        )
        let look = SwatchLook(isEnabled: isEnabled, in: theme.palette)
        let shape = SwatchLook<Color>.shape(isTile: tileSide != nil, corners: theme.corners)
        let faceShape = shape.inset(by: metrics.ringInset)
        ZStack {
            face
                .frame(width: metrics.faceSide, height: metrics.faceSide)
                .allowsHitTesting(false)
                .overlay {
                    if !isAvailable {
                        SwatchStrike()
                            .stroke(look.strikeHalo, lineWidth: metrics.strikeHaloWidth)
                        SwatchStrike()
                            .stroke(look.strike, lineWidth: metrics.strikeWidth)
                    }
                }
                .clipShape(faceShape)
                .overlay(faceShape.strokeBorder(look.edge, lineWidth: metrics.edgeWidth))
                .opacity(isEnabled ? 1 : theme.opacities.disabled)
            shape
                .strokeBorder(look.ring, lineWidth: metrics.ringWidth)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: metrics.side, height: metrics.side)
        .animation(theme.motion.animation(.quick), value: isSelected)
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver and touch get from a swatch: VoiceOver skips it, since the button around it names the colour
    /// and says whether it's chosen, and it takes taps over at least ``HitArea/minimumSize`` as that button's label.
    nonisolated static var accessibility: ViewAccessibility {
        .controlPart
    }
}

extension Swatch where Face == Color {
    /// Creates a swatch of one colour.
    ///
    /// - Parameters:
    ///   - color: The colour something comes in.
    ///   - isSelected: Whether it's the chosen one: ringed in the accent.
    ///   - isAvailable: Whether it can be chosen now; struck through when it can't.
    public init(_ color: Color, isSelected: Bool = false, isAvailable: Bool = true) {
        self.init(isSelected: isSelected, isAvailable: isAvailable) { color }
    }
}

/// The colours of a swatch's ring, edge and strike, from any palette: the view reads them from a `Palette<Color>`, and
/// the tests check them on a `Palette<SRGBColor>`.
struct SwatchLook<Value> {
    /// The ring around a selected swatch: the accent's text colour, or the kit's disabled colour while disabled.
    let ring: Value
    /// The edge around every swatch: the palette's outline, which stands out at 3:1 on every surface.
    let edge: Value
    /// The line through an unavailable swatch: the secondary text colour, which reads on every surface.
    let strike: Value
    /// The halo either side of the line: the background, so the line shows on any colour.
    let strikeHalo: Value

    /// The colours of a swatch, enabled or not, in `palette`.
    init(isEnabled: Bool, in palette: Palette<Value>) {
        ring = isEnabled ? palette.accent.text : SurfaceContent.disabled.text(in: palette)
        edge = palette.outline
        strike = palette.secondaryText
        strikeHalo = palette.background
    }

    /// A swatch's shape with `corners`: a small control's, a circle where controls are capsules; or, for a tile's
    /// face, the medium corners the theme gives tiles.
    static func shape(isTile: Bool, corners: Theme.Corners) -> SurfaceShape {
        isTile ? .roundedRectangle(radius: corners.medium) : corners.squareControl
    }
}

/// The sizes of a swatch's parts, in points.
struct SwatchMetrics: Hashable {
    /// How far a swatch grows with Dynamic Type: with the text, up to half as large again.
    static let growth = DynamicTypeGrowth.halfAgain

    /// The colour's side.
    let faceSide: CGFloat
    /// The selection ring's width: the theme's emphasized edge.
    let ringWidth: CGFloat
    /// The gap between the colour and the ring: the theme's smallest space.
    let gap: CGFloat
    /// The edge around the colour: the theme's edge on what people act on, and at least a hairline.
    let edgeWidth: CGFloat
    /// The line through an unavailable swatch: the theme's emphasized edge.
    let strikeWidth: CGFloat
    /// The line with its halo: a thin edge either side of it.
    let strikeHaloWidth: CGFloat

    /// The metrics of a swatch whose colour is `baseSide` across at the default text size, while text is drawn at
    /// `textScale` times that size, with the theme's `borders` and `spacing`, on a screen of `displayScale` pixels a
    /// point.
    init(baseSide: CGFloat, textScale: CGFloat, borders: Theme.Borders, spacing: Spacing, displayScale: CGFloat) {
        faceSide = Self.growth.scaled(baseSide, textScale: textScale)
        ringWidth = borders.emphasized.points(displayScale: displayScale)
        gap = spacing.xxSmall
        edgeWidth = max(borders.interactive, .hairline).points(displayScale: displayScale)
        strikeWidth = borders.emphasized.points(displayScale: displayScale)
        strikeHaloWidth = strikeWidth + 2 * Theme.BorderWidth.thin.points(displayScale: displayScale)
    }

    /// How far the colour sits in from the swatch's edge: the ring and the gap.
    var ringInset: CGFloat {
        ringWidth + gap
    }

    /// The whole swatch's side: the colour with room for the ring around it.
    var side: CGFloat {
        faceSide + 2 * ringInset
    }
}

/// A line from the bottom-left corner to the top-right one, as a slash is drawn: the same in either direction of
/// reading, since it points nowhere.
struct SwatchStrike: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

#Preview("Swatch") {
    ThemesPreview {
        Swatch(Color(red: 0.11, green: 0.2, blue: 0.45), isSelected: true)
        Swatch(.white)
        Swatch(Color(red: 0.42, green: 0.45, blue: 0.2), isAvailable: false)
        Swatch(Color(red: 0.6, green: 0.1, blue: 0.15)).disabled(true)
        Swatch(isSelected: true) {
            LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
