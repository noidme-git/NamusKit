import SwiftUI

/// One ``Highlight`` as a card shows it: its symbol, where it has one, and its words, in caption type and its tone; or,
/// where a name's line has no room for the words, its symbol alone, in the same look.
///
/// The one place the kit draws a highlight, so a product's "Bestseller" and a profile's "Liked you" read alike. The
/// words wrap rather than being cut, and VoiceOver reads them, skipping the symbol, which says the same thing. Drawn
/// without its words, it draws nothing for a highlight with no symbol, and the view around it reads the words. It only
/// draws, and writes nothing to the log.
///
/// - Made of: a label in ``CaptionLabelStyle``, in the highlight's tone, with an ``Icon``.
/// - Used by: ``CartRow``'s highlights, ``ListingRow``, ``ProductCard``, ``ProfileCard``, ``ProfileTile`` and
///   ``PromotionTile``, ``GeneratedAnswerCard``'s disclosure, and the status after a name in ``PersonTitle``,
///   ``RequestRow`` and ``ThreadRow``.
package struct HighlightLabel: View {
    let highlight: Highlight
    /// Whether the words show; without them, the symbol alone, where the highlight has one.
    var showsTitle = true

    /// `highlight`, with its words where `showsTitle`, or its symbol alone.
    package init(highlight: Highlight, showsTitle: Bool = true) {
        self.highlight = highlight
        self.showsTitle = showsTitle
    }

    package var body: some View {
        if showsTitle {
            Label {
                highlight.title
            } icon: {
                if let systemImage = highlight.systemImage {
                    Icon(systemImage: systemImage, coloring: .inherited)
                }
            }
            .labelStyle(CaptionLabelStyle(tone: highlight.tone))
        } else if let systemImage = highlight.systemImage {
            Icon(systemImage: systemImage, coloring: .inherited)
                .textLook(CaptionLabelStyle.look(tone: highlight.tone))
        }
    }
}
