import SwiftUI

extension SearchSuggestionRow {
    /// Shows a small photo of the suggestion, such as a product's, loaded through the app's ``ImageLoader``, at the
    /// row's leading edge in place of its kind's symbol.
    ///
    /// ```swift
    /// SearchSuggestionRow(product.name, scope: Text("in Audio"), index: index) {
    ///     open(product)
    /// }
    /// .photo(product.photo)
    /// ```
    ///
    /// It returns a ``SearchSuggestionPhotoRow``, which reads, acts and writes as the row does.
    ///
    /// - Parameter reference: The photo to load; nil for none, which keeps the kind's symbol.
    public func photo(_ reference: ImageReference?) -> SearchSuggestionPhotoRow {
        SearchSuggestionPhotoRow(row: self, reference: reference)
    }
}

/// A search suggestion with a small photo of what it suggests, such as a product's, in place of its kind's symbol:
/// what `photo(_:)` on ``SearchSuggestionRow`` returns.
///
/// The photo is a square the theme sizes, a large control's side, at the row's leading edge, and the words, and the
/// scope under them, wrap beside it. While it loads, and where its load fails, the kit's placeholder stands in its
/// place; a tap on the row still chooses the suggestion, as the placeholder takes no tap of its own. Without a photo
/// it's the row as it was, its kind's symbol leading.
///
/// VoiceOver reads it as the row, "Wireless earbuds, in Audio, suggestion", and never the photo, loading, loaded or
/// failed. It writes what the row writes under "ui.search-suggestion-row", never its words or scope; the photo's load
/// writes what every ``LoadedImage``'s does under "ui.loaded-image", never the reference in the clear.
///
/// - Made of: the ``SearchSuggestionRow``, laid out with a ``LoadedImage`` in its symbol's place, through
///   `\.imageLoader`.
/// - Used by: `photo(_:)` on ``SearchSuggestionRow``, and an app's search suggestions for products, places and people.
public struct SearchSuggestionPhotoRow: View {
    /// The row the photo leads.
    let row: SearchSuggestionRow
    /// The photo to load; nil for none.
    let reference: ImageReference?

    @Environment(\.resolvedTheme) private var theme

    /// The row, with its photo where it has one.
    public var body: some View {
        if let reference {
            let side = SearchSuggestionRowLook.photoSide(in: theme)
            // Inside the row's button: a failed load shows the placeholder alone, so the row keeps every tap.
            row.laidOut(
                leading: LoadedImage(reference, failure: .placeholder)
                    .frame(width: side, height: side)
                    .viewAccessibility(SearchSuggestionRowLook.photoAccessibility)
            )
        } else {
            row
        }
    }
}

extension SearchSuggestionRowLook {
    /// The photo says nothing the row's words don't: VoiceOver skips it, loading, loaded or failed.
    static let photoAccessibility = ViewAccessibility.hidden

    /// The side of a suggestion's photo in `theme`: a large control's, which sits inside the theme's row height.
    static func photoSide(in theme: ResolvedTheme) -> CGFloat {
        theme.sizes.controlSide(.large)
    }
}
