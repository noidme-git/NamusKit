import NamusKitCore
import SwiftUI

/// One colour or pattern something comes in, as a choice in a picker.
///
/// The swatch is the colour, or the pattern's image loaded through the app's ``ImageLoader``, in the shape of the
/// theme's square controls: a circle where controls are capsules. An edge in the palette's outline colour keeps a
/// white swatch visible on a white screen. Selected, a ring in the accent's colour surrounds it, with a gap, so
/// selection shows by shape as well as colour; the ring's room is kept either way, so selecting one doesn't move the
/// others. Unavailable, such as sold out in that colour, it's struck through, with a halo that keeps the line visible
/// on any colour. Disabled, as `.disabled(true)` makes it, it fades. Its colour's size follows the control size and
/// the theme's density, 28 points across at the regular ones; it grows with Dynamic Type, up to half as large again,
/// and takes taps over at least ``HitArea/minimumSize`` when it's a button's label.
///
/// ```swift
/// Button { colour = option } label: {
///     Swatch(option.fill, isSelected: colour == option, isAvailable: option.inStock)
/// }
/// .accessibilityLabel(option.name)
/// .accessibilityAddTraits(colour == option ? .isSelected : [])
/// ```
///
/// VoiceOver skips the swatch: the control around it names the colour and says whether it's selected or unavailable.
/// A pattern shows the palette's fill until its image loads, and if it can't; its image's loads are written to the log
/// under "ui.swatch": loaded at debug, failed at warning with the error's summary, and no loader in the environment at
/// notice, each with the image's identifier redacted.
public struct Swatch: View {
    private let fill: SwatchFill
    private let isSelected: Bool
    private let isAvailable: Bool

    /// Creates a swatch.
    ///
    /// - Parameters:
    ///   - fill: The colour or the pattern.
    ///   - isSelected: Whether it's the chosen one: ringed in the accent.
    ///   - isAvailable: Whether it can be chosen now; struck through when it can't.
    public init(_ fill: SwatchFill, isSelected: Bool = false, isAvailable: Bool = true) {
        self.fill = fill
        self.isSelected = isSelected
        self.isAvailable = isAvailable
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.controlSize) private var controlSize
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    /// The swatch.
    public var body: some View {
        let metrics = SwatchMetrics(
            baseSide: theme.density.controlSide(controlSize),
            textScale: textScale / 100,
            borders: theme.borders,
            spacing: theme.spacing,
            displayScale: displayScale
        )
        let look = SwatchLook(isEnabled: isEnabled, in: theme.palette)
        let shape = theme.corners.squareControl
        let face = shape.inset(by: metrics.ringInset)
        ZStack {
            SwatchFace(fill: fill, pixelSide: metrics.faceSide * displayScale)
                .overlay {
                    if !isAvailable {
                        SwatchStrike()
                            .stroke(look.strikeHalo, lineWidth: metrics.strikeHaloWidth)
                        SwatchStrike()
                            .stroke(look.strike, lineWidth: metrics.strikeWidth)
                    }
                }
                .clipShape(face)
                .overlay(face.strokeBorder(look.edge, lineWidth: metrics.edgeWidth))
                .opacity(isEnabled ? 1 : SwatchLook<Color>.disabledOpacity)
            shape
                .strokeBorder(look.ring, lineWidth: metrics.ringWidth)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: metrics.side, height: metrics.side)
        .animation(theme.motion.animation(.quick), value: isSelected)
        .minimumHitArea()
        .accessibilityHidden(true)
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

    /// How far a disabled swatch fades: as far as a disabled control's label on glass.
    static var disabledOpacity: Double {
        GlassSurfaceColors<Value>.disabledOpacity
    }

    /// The colours of a swatch, enabled or not, in `palette`.
    init(isEnabled: Bool, in palette: Palette<Value>) {
        ring = isEnabled ? palette.accent.text : SurfaceContent.disabled.text(in: palette)
        edge = palette.outline
        strike = palette.secondaryText
        strikeHalo = palette.background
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

/// A line from the bottom-leading corner to the top-trailing one.
private struct SwatchStrike: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

/// The colour, or the pattern's image.
private struct SwatchFace: View {
    let fill: SwatchFill
    let pixelSide: CGFloat

    var body: some View {
        switch fill {
        case .color(let color):
            Rectangle().fill(color)
        case .image(let reference):
            SwatchImage(reference: reference, pixelSide: pixelSide)
        }
    }
}

/// A pattern's image, loaded through the app's loader, on the palette's fill until it's there.
private struct SwatchImage: View {
    let reference: ImageReference
    let pixelSide: CGFloat

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    @State private var image: Image?

    var body: some View {
        Rectangle()
            .fill(theme.palette.fill)
            .overlay {
                if let image {
                    image
                        .resizable()
                        .scaledToFill()
                }
            }
            .task(id: reference.id) {
                image = nil
                let result = await ImageLoadResult.load(
                    reference,
                    pixelSize: CGSize(width: pixelSide, height: pixelSide),
                    with: loader
                )
                image = SwatchEvents(log: log).finished(result, for: reference)
            }
    }
}

/// What a swatch writes to the log, under "ui.swatch": how its pattern's image load ended, through
/// ``finished(_:for:)``.
struct SwatchEvents {
    private let log: Log

    /// Events written to `log`, under the swatch's category.
    init(log: Log) {
        self.log = log.component(.swatch)
    }

    /// Writes how loading `reference` ended, and returns the image to show, if there's one. A cancelled load writes
    /// nothing: the swatch went, or asked for another image.
    func finished(_ result: ImageLoadResult, for reference: ImageReference) -> Image? {
        switch result {
        case .loaded(let image):
            log.debug("imageLoaded image=\(redacted: reference.id)")
            return image
        case .failed(let error):
            log.warning("imageLoadFailed image=\(redacted: reference.id) error=\(error)")
            return nil
        case .cancelled:
            return nil
        case .noLoader:
            log.notice("imageLoaderMissing image=\(redacted: reference.id)")
            return nil
        }
    }
}

#Preview("Swatch") {
    ThemesPreview {
        Swatch(.color(Color(red: 0.11, green: 0.2, blue: 0.45)), isSelected: true)
        Swatch(.color(.white))
        Swatch(.color(Color(red: 0.42, green: 0.45, blue: 0.2)), isAvailable: false)
        Swatch(.color(Color(red: 0.6, green: 0.1, blue: 0.15))).disabled(true)
        Swatch(.image(ImageReference(id: "pattern")))
    }
}
