import SwiftUI

extension View {
    /// Keeps room on `edges` for the ink the text in this view draws past its lines.
    ///
    /// A text's frame is its lines' typographic box, and Devanagari, Tamil and Telugu draw past it: vowel signs and
    /// conjuncts above the headline and below the baseline, and a consonant's below-mark, such as Devanagari's rakar,
    /// before its first letter. Where a view's text meets its own edge with nothing around it, such as a title above
    /// a control or a caption under a price, those marks spill out of the view, onto what's next to it or into a clip.
    /// This keeps the theme's smallest spacing on `edges`, grown with the text, so they stay inside.
    ///
    /// Apply it to the block of text that meets the edge, not to a whole view whose edge is a fill, a control or a
    /// scrolling row: a fill already holds its text's marks, and a scrolling row runs to the edge.
    ///
    /// - Parameter edges: The edges the text meets; every edge by default.
    func textInkRoom(_ edges: Edge.Set = .all) -> some View {
        modifier(TextInkRoom(edges: edges))
    }
}

/// The room a block of text keeps for the ink its scripts draw past its lines.
private struct TextInkRoom: ViewModifier {
    let edges: Edge.Set

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale

    func body(content: Content) -> some View {
        content.padding(edges, TextInkRoomLook.length(spacing: theme.spacing, textScale: textScale))
    }
}

/// How much room text keeps for its ink.
enum TextInkRoomLook {
    /// The room text drawn at `textScale` times its default size keeps on an edge: the theme's smallest spacing, 2
    /// points at the regular density, which holds the farthest any of the kit's scripts reach past a line at the
    /// default size, grown with the text as its marks grow, in whole points.
    static func length(spacing: Spacing, textScale: CGFloat) -> CGFloat {
        DynamicTypeGrowth.withText.scaled(spacing.xxSmall, textScale: textScale)
    }
}
