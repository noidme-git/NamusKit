import SwiftUI

/// The colours an icon draws in: its glyph's, and the fill of the shape behind it when it's filled. From any palette:
/// the icon reads them from a `Palette<Color>`, and the tests check them on a `Palette<SRGBColor>`.
struct IconStyle<Value> {
    /// The glyph's colour; nil to keep the colour of what the icon sits on.
    let glyph: Value?
    /// The fill behind a filled icon's glyph; nil when it isn't filled.
    let fill: Value?

    /// The colours of an icon in `coloring`, or, when it's filled with a tone, the tone's fill and the content colour
    /// that reads on it.
    init(coloring: Icon.Coloring, tone: Tone?, in palette: Palette<Value>) {
        if let tone {
            self.init(glyph: palette[tone].onFill, fill: palette[tone].fill)
        } else {
            self.init(glyph: coloring.color(in: palette), fill: nil)
        }
    }

    /// An icon's colours: its glyph's, and its fill's.
    fileprivate init(glyph: Value?, fill: Value?) {
        self.glyph = glyph
        self.fill = fill
    }
}

extension IconStyle where Value == Color {
    /// The colours of an icon in `coloring`, in `theme`, filled with `fill` or not: on a colour the app chose, the
    /// glyph that reads there.
    init(coloring: Icon.Coloring, fill: Icon.Fill?, in theme: ResolvedTheme) {
        switch fill {
        case .tone(let tone)?:
            self.init(coloring: coloring, tone: tone, in: theme.palette)
        case .color(let color)?:
            let light = theme.theme.palette(for: Appearance(colorScheme: .light, contrast: theme.settings.contrast))
            self.init(glyph: Color(GlyphOnAppColor(fill: color, darkText: light.primaryText)), fill: color)
        case nil:
            self.init(coloring: coloring, tone: nil, in: theme.palette)
        }
    }
}

/// A glyph's colour on a fill the app chose, worked out where it's drawn, as the fill may follow the appearance: white
/// where white reads on the fill as a mark, at 3:1, and otherwise the palette's dark text, where that reads better.
struct GlyphOnAppColor: ShapeStyle, Hashable {
    /// The app's fill.
    let fill: Color
    /// The palette's darkest text: the light appearance's.
    let darkText: SRGBColor

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Self.glyph(on: SRGBColor(fill.resolve(in: environment)), darkText: darkText).resolved
    }

    /// The glyph on `fill`: white where it reaches 3:1, as icons on strong colours are; else whichever of white and
    /// `darkText` contrasts more.
    static func glyph(on fill: SRGBColor, darkText: SRGBColor) -> SRGBColor {
        let white = SRGBColor.white
        let whiteContrast = white.contrastRatio(with: fill)
        guard !ContrastRequirement.nonText.isMet(by: whiteContrast) else { return white }
        return darkText.contrastRatio(with: fill) > whiteContrast ? darkText : white
    }
}
