import SwiftUI

/// The ink the kit draws over a picture that can be light or dark anywhere, such as a camera's view or a photo: a light
/// ink with a dark edge blurred around it, from the theme's palettes, so the marks show on both. From any palettes:
/// the views draw the `SRGBColor`s, and the tests check them.
///
/// One look, so a change to how marks read over pictures reaches every mark at once: ``ViewfinderFrame``'s corners and
/// the text of `watermark(_:)`.
struct MediaInkLook<Value> {
    /// The ink: the dark appearance's text, light on any picture.
    let ink: Value
    /// The edge around it: the light appearance's text, dark on any picture.
    let edge: Value

    /// The colours from the `light` and `dark` appearances' palettes.
    init(light: Palette<Value>, dark: Palette<Value>) {
        ink = dark.primaryText
        edge = light.primaryText
    }

    /// The blur of the dark edge around the ink, in points: narrow, so it outlines the ink without a halo, and the same
    /// at every density and text size.
    var edgeRadius: CGFloat {
        1
    }
}

extension MediaInkLook where Value == SRGBColor {
    /// The colours from `theme`'s palettes, at the contrast it's drawn with.
    init(_ theme: ResolvedTheme) {
        self.init(light: theme.palette(for: .light), dark: theme.palette(for: .dark))
    }
}
