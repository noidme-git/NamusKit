import SwiftUI

extension View {
    /// Marks this view, such as a photo shown to someone, with `text` across it, faint and repeated, so a copy of it
    /// shared on can be traced to the person who was shown it.
    ///
    /// The text runs at an angle in rows over the whole view, in the theme's caption type: a light ink with a dark
    /// edge, faint enough to look through, so it shows on light and dark photos alike. It never takes taps, and
    /// VoiceOver skips it. Pass nil to show the view unmarked.
    ///
    /// ```swift
    /// LoadedPhoto(photo)
    ///     .watermark(Text(verbatim: viewer.memberID))
    /// ```
    ///
    /// Don't count on a watermark to stop copies; it only helps trace them, and a screenshot crop can cut it. Don't
    /// mark text people need to read. It's faint text, not a material behind content, so Reduce Transparency leaves it
    /// as it is, and nothing in it moves. It only draws, and writes nothing to the log: the text is never logged.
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
        let mark = text?
            .font(theme.typography.font(.caption).weight(.semibold))
            .foregroundStyle(look.ink)
        let spacing = theme.spacing.xxLarge
        content.overlay {
            Canvas { context, size in
                guard let mark else { return }
                let resolved = context.resolve(mark)
                let tile = resolved.measure(in: size)
                guard tile.width > 0, tile.height > 0 else { return }
                context.opacity = WatermarkLook.opacity
                context.addFilter(.shadow(color: look.edge, radius: WatermarkLook.edgeRadius))
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: WatermarkLook.angle)
                for point in WatermarkLook.positions(tile: tile, spacing: spacing, covering: size) {
                    context.draw(resolved, at: point, anchor: .center)
                }
            }
            .allowsHitTesting(false)
            .accessibilityReading(WatermarkLook.reading)
        }
    }
}

/// A watermark's colours, angle and faintness, and where its copies go.
struct WatermarkLook {
    /// How opaque the mark is: faint enough to see the photo through.
    static let opacity = 0.22
    /// The angle the rows run at.
    static let angle = Angle.degrees(-30)
    /// The blur of the dark edge around the light ink, in points.
    static let edgeRadius: CGFloat = 1
    /// What VoiceOver reads for the mark: nothing, so it never reads the text or gets in the way of the view.
    static let reading = AccessibilityReading.hidden

    /// The ink: the dark appearance's text, light on any photo.
    let ink: Color
    /// The edge around it: the light appearance's text, dark on any photo.
    let edge: Color

    /// The colours from `theme`'s palettes, at the contrast it's drawn with.
    init(_ theme: ResolvedTheme) {
        let contrast = theme.settings.contrast
        ink = Color(theme.theme.palette(for: Appearance(colorScheme: .dark, contrast: contrast)).primaryText)
        edge = Color(theme.theme.palette(for: Appearance(colorScheme: .light, contrast: contrast)).primaryText)
    }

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
