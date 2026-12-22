import SwiftUI

/// One ``Highlight`` as a card shows it: its symbol, where it has one, and its words, in caption type and its tone.
///
/// The one place the kit draws a highlight, so a product's "Bestseller" and a profile's "Liked you" read alike. The
/// words wrap rather than being cut, and VoiceOver reads them, skipping the symbol, which says the same thing. It only
/// draws, and writes nothing to the log.
///
/// - Made of: a label in ``CaptionLabelStyle``, in the highlight's tone, with an ``Icon``.
/// - Used by: ``CartRow``'s highlights, ``ListingRow``, ``ProductCard``, ``ProfileCard``, ``ProfileTile`` and
///   ``PromotionTile``, and ``GeneratedAnswerCard``'s disclosure.
struct HighlightLabel: View {
    let highlight: Highlight

    var body: some View {
        Label {
            highlight.title
        } icon: {
            if let systemImage = highlight.systemImage {
                Icon(systemImage: systemImage, coloring: .inherited)
            }
        }
        .labelStyle(CaptionLabelStyle(tone: highlight.tone))
    }
}
