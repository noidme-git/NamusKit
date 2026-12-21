import SwiftUI

extension View {
    /// Marks this view, such as a photo shown to someone, with `text` across it, faint and repeated, so a copy of it
    /// shared on can be traced to the person who was shown it.
    ///
    /// The text runs at an angle in rows over the whole view, in the theme's caption type: a light ink with a dark
    /// edge, faint enough to look through, so it shows on light and dark photos alike. How faint it is and how far its
    /// edge blurs are its tokens' (``WatermarkTokens``). It never takes taps, and VoiceOver skips it. Pass nil to show
    /// the view unmarked.
    ///
    /// ```swift
    /// Image(decorative: photo, scale: 1)
    ///     .resizable()
    ///     .scaledToFit()
    ///     .watermark(Text(verbatim: viewerID))
    /// ```
    ///
    /// Don't count on a watermark to stop copies; it only helps trace them, and a screenshot crop can cut it. Don't
    /// mark text people need to read. It's faint text, not a material behind content, so Reduce Transparency leaves it
    /// as it is, and nothing in it moves. It only draws, and writes nothing to the log: the text is never logged.
    ///
    /// - Made of: rows of the text in the theme's caption type, in the watermark's ink and edge, at its tokens'
    ///   opacity and blur, on a `Canvas` over the view.
    /// - Used by: an app's photos and documents shown to one person.
    ///
    /// - Parameter text: What to mark the view with, such as the viewer's member ID; nil for no mark.
    public func watermark(_ text: Text?) -> some View {
        modifier(WatermarkModifier(text: text))
    }

    /// Marks this view with `text`, shown as it is, such as an ID; nil for no mark. It marks the view as the
    /// `Text` form does.
    ///
    /// - Parameter text: What to mark the view with; nil for no mark.
    @_disfavoredOverload
    public func watermark<Mark: StringProtocol>(_ text: Mark?) -> some View {
        watermark(text.map { Text(verbatim: String($0)) })
    }
}

/// Draws a mark's text in rows over the view, at an angle.
private struct WatermarkModifier: ViewModifier {
    let text: Text?

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let look = WatermarkLook(theme)
        let metrics = WatermarkMetrics(theme.components.watermark)
        let mark = text?
            .font(WatermarkLayout.text.font(in: theme.typography))
            .foregroundStyle(Color(look.ink))
        let edge = Color(look.edge)
        let spacing = theme.spacing.xxLarge
        content.overlay {
            Canvas { context, size in
                guard let mark else { return }
                let resolved = context.resolve(mark)
                let tile = resolved.measure(in: size)
                guard tile.width > 0, tile.height > 0 else { return }
                context.opacity = metrics.opacity
                context.addFilter(.shadow(color: edge, radius: metrics.edgeBlur))
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: WatermarkLayout.angle)
                for point in WatermarkLayout.positions(tile: tile, spacing: spacing, covering: size) {
                    context.draw(resolved, at: point, anchor: .center)
                }
            }
            .allowsHitTesting(false)
            .viewAccessibility(WatermarkLayout.accessibility)
        }
    }
}

/// A watermark's colours: a light ink with a dark edge, so it shows on light and dark photos alike. From any palettes:
/// the view draws the `SRGBColor`s, and the tests check them.
struct WatermarkLook<Value> {
    /// The ink: the dark appearance's text, light on any photo.
    let ink: Value
    /// The edge around it: the light appearance's text, dark on any photo.
    let edge: Value

    /// The colours from the `light` and `dark` appearances' palettes.
    init(light: Palette<Value>, dark: Palette<Value>) {
        ink = dark.primaryText
        edge = light.primaryText
    }
}

extension WatermarkLook where Value == SRGBColor {
    /// The colours from `theme`'s palettes, at the contrast it's drawn with.
    init(_ theme: ResolvedTheme) {
        self.init(light: theme.palette(for: .light), dark: theme.palette(for: .dark))
    }
}

/// How faint a watermark is and how far its edge blurs where it's drawn: its tokens over the kit's own, kept safe.
struct WatermarkMetrics: Hashable {
    /// How opaque the mark is where its tokens give no opacity: faint enough to see the photo through.
    static let standardOpacity = 0.22
    /// How far the dark edge blurs where its tokens give no blur, in points.
    static let standardEdgeBlur: CGFloat = 1

    /// How opaque the mark is, from 0 to 1.
    let opacity: Double
    /// How far the dark edge around the light ink blurs, in points, the same at every density and text size.
    let edgeBlur: CGFloat

    /// The metrics of a watermark with `tokens`. Neither value depends on the theme's density.
    init(_ tokens: WatermarkTokens) {
        opacity = Double(TokenSafety.share(CGFloat(tokens.opacity ?? Self.standardOpacity)))
        edgeBlur = TokenSafety.length(tokens.edgeBlur ?? Self.standardEdgeBlur)
    }
}

/// A watermark's type and angle, and where its copies go.
enum WatermarkLayout {
    /// The mark's type: a label's weight at the caption size, in the ink the watermark gives it.
    static let text = TextLook(.label, textStyle: .caption, coloring: .inherited)
    /// The angle the rows run at.
    static let angle = Angle.degrees(-30)
    /// What VoiceOver reads for the mark: nothing, so it never reads the text or gets in the way of the view.
    static let accessibility = ViewAccessibility.hidden

    /// The centres of the copies of a mark `tile` wide and tall, `spacing` apart, around the middle of a view of
    /// `size`, far enough out that the rotated rows cover every corner.
    static func positions(tile: CGSize, spacing: CGFloat, covering size: CGSize) -> [CGPoint] {
        let stepX = tile.width + spacing
        let stepY = tile.height + spacing
        let reach = (size.width * size.width + size.height * size.height).squareRoot() / 2
        let columns = Int((reach / stepX).rounded(.up))
        let rows = Int((reach / stepY).rounded(.up))
        return (-rows...rows).flatMap { row in
            (-columns...columns).map { column in
                // Every other row is offset by half a step, so the copies don't line up into columns.
                let shift = row.isMultiple(of: 2) ? 0 : stepX / 2
                return CGPoint(x: CGFloat(column) * stepX + shift, y: CGFloat(row) * stepY)
            }
        }
    }
}

#Preview("Watermark") {
    ThemesPreview {
        WatermarkPreview()
    }
}

/// A stand-in photo, a gradient of the palette's fills, marked with an ID.
private struct WatermarkPreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        LinearGradient(
            colors: [theme.palette.accent.fill, theme.palette.surface, theme.palette.warning.fill],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .frame(width: 160, height: 120)
        .watermark("member-4821")
    }
}
