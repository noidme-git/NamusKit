import SwiftUI

extension View {
    /// Draws this view's content in `color`, or, where it's nil, in the style around it: the colour of the words beside
    /// it or of the surface it's on, or the default where nothing sets one.
    ///
    /// The kit's one way to keep the colour around a view. SwiftUI's `.foreground` isn't that: set as a view's style,
    /// it's the default colour, so an icon meant to take the colour of the words beside it, such as a countdown's
    /// hourglass, was drawn black.
    ///
    /// Whether there's a colour should stay the same for a view's life, as an icon's or a text look's colouring does:
    /// content that goes from a colour to none, or back, is drawn as a new view.
    ///
    /// - Used by: every kit view that draws words or a symbol, mostly through the kit's text looks and icons.
    func foregroundStyle(orInherited color: Color?) -> some View {
        modifier(InheritedForegroundStyle(color: color))
    }
}

/// A colour for content, or none, so it keeps the style around it.
private struct InheritedForegroundStyle: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            content.foregroundStyle(color)
        } else {
            content
        }
    }
}
