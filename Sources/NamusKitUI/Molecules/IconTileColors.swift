import SwiftUI

/// The colours an icon tile draws in: its glyph's, and the fill of the shape behind it. From any palette: the tile
/// reads them from a `Palette<Color>`, and the tests check them on a `Palette<SRGBColor>`.
struct IconTileColors<Value> {
    /// The glyph's colour, which reads on the fill.
    let glyph: Value
    /// The fill behind the glyph.
    let fill: Value

    /// The colours of a tile filled with `tone`: the tone's fill, and the content colour that reads on it.
    init(tone: Tone, in palette: Palette<Value>) {
        self.init(glyph: palette[tone].onFill, fill: palette[tone].fill)
    }

    /// A tile's colours: its glyph's, and its fill's.
    fileprivate init(glyph: Value, fill: Value) {
        self.glyph = glyph
        self.fill = fill
    }
}

extension IconTileColors where Value == Color {
    /// The colours of a tile filled with `fill`, in `theme`: on a colour the app chose, the glyph that reads there.
    init(_ fill: IconTile.Fill, in theme: ResolvedTheme) {
        switch fill {
        case .tone(let tone):
            self.init(tone: tone, in: theme.palette)
        case .color(let color):
            let light = theme.palette(for: .light)
            self.init(glyph: Color(GlyphOnAppColor(fill: color, darkText: light.primaryText)), fill: color)
        }
    }
}

/// A glyph's colour on a fill the app chose, worked out where it's drawn, as the fill may follow the appearance: white
/// where white reads on the fill as a mark does there, at 3:1, or 4.5:1 with Increase Contrast, and otherwise the
/// palette's dark text, where that reads better.
struct GlyphOnAppColor: ShapeStyle, Hashable {
    /// The app's fill.
    let fill: Color
    /// The palette's darkest text: the light appearance's.
    let darkText: SRGBColor

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Self.glyph(on: SRGBColor(fill.resolve(in: environment)), darkText: darkText, in: Appearance(environment))
            .resolved
    }

    /// The glyph on `fill` in `appearance`: white where it reaches what a mark needs there, as icons on strong colours
    /// do; else whichever of white and `darkText` contrasts more.
    static func glyph(on fill: SRGBColor, darkText: SRGBColor, in appearance: Appearance) -> SRGBColor {
        let white = SRGBColor.white
        let whiteContrast = white.contrastRatio(with: fill)
        guard !ContrastRequirement.nonText(in: appearance).isMet(by: whiteContrast) else { return white }
        return darkText.contrastRatio(with: fill) > whiteContrast ? darkText : white
    }
}
