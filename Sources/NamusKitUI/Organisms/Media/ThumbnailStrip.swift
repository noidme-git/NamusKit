import SwiftUI

/// A row of small square pictures that scrolls sideways, each a button that opens its picture: the photos under a
/// gallery's pages, with the one showing ringed in the accent, or the photos under a review.
///
/// Each picture loads through ``LoadedImage``, and a video's carries a small play mark. VoiceOver reads each as one
/// button, by its image's own label, or its kind, "Photo" or "Video", with its place among them, "2 of 7", and the one
/// showing as selected; the ring is never the only sign of it. Each takes taps over at least ``HitArea/minimumSize``.
///
/// It writes nothing itself: the view it's in writes each tap under its own category, by index.
///
/// Internal: ``ProductGallery`` and ``ReviewRow`` share it, so a picture's strip looks, reads and opens one way.
struct ThumbnailStrip: View {
    /// The pictures, in order.
    let items: [GalleryItem]
    /// The index of the picture showing, ringed and read as selected; nil where none is, as under a review.
    let selection: Int?
    /// Each picture's side.
    let side: CGFloat
    /// The space between pictures.
    let spacing: CGFloat
    /// Opens the picture at an index.
    let open: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isSelected = index == selection
                    Button {
                        open(index)
                    } label: {
                        ThumbnailStripPicture(item: item, isSelected: isSelected)
                            .frame(width: side, height: side)
                    }
                    .buttonStyle(MarkButtonStyle())
                    .viewAccessibility(
                        ThumbnailStripLook.accessibility(item, at: index, of: items.count, isSelected: isSelected)
                    ) { (_: ThumbnailStripLook.Action) in
                        open(index)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

/// One picture of the strip, with a video's play mark, and the ring while it's the one showing.
private struct ThumbnailStripPicture: View {
    let item: GalleryItem
    let isSelected: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
        LoadedImage(item.image, preview: item.preview)
            .overlay {
                if item.kind.isVideo {
                    Icon(systemImage: "play.fill", coloring: .inherited, textStyle: .caption)
                        .padding(theme.spacing.xxSmall)
                        .surface(.overlayOnMedia, in: Circle())
                        .viewAccessibility(.hidden)
                }
            }
            .overlay {
                shape
                    .strokeBorder(theme.palette.accent.text, lineWidth: theme.borders.emphasized.points(
                        displayScale: displayScale
                    ))
                    .opacity(isSelected ? 1 : 0)
            }
            .animation(theme.motion.animation(.quick), value: isSelected)
    }
}

/// What a strip's picture reads as.
enum ThumbnailStripLook {
    /// The one thing VoiceOver's activation does: open the picture.
    enum Action: Hashable, Sendable {
        case open
    }

    /// What VoiceOver hears of `item`, at `index` of `count`: one button, by its image's label or its kind, with its
    /// place among the pictures, and selected while it's the one showing.
    static func accessibility(
        _ item: GalleryItem,
        at index: Int,
        of count: Int,
        isSelected: Bool
    ) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(label(of: item)),
            value: .kit(PositionWords.ofTotal(index + 1, count)),
            traits: isSelected ? [.isButton, .isSelected] : .isButton,
            activation: ViewAccessibility.ActionValue(Action.open)
        )
    }

    /// An item's name: its image's own label where the app gave one, else its kind, "Photo" or "Video".
    static func label(of item: GalleryItem) -> ViewAccessibility.Words {
        if let label = item.image?.accessibilityLabel {
            .given(label)
        } else {
            .kit(item.kind.words)
        }
    }
}
