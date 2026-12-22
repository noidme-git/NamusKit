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
    /// The photo is a square the theme sizes, a large control's side, and the words, and the scope under them, wrap
    /// beside it. While it loads, and where its load fails, the kit's placeholder stands in its place; a tap on the
    /// row still chooses the suggestion, as the placeholder takes no tap of its own. Without a photo the kind's symbol
    /// leads, and a photo given later takes its place in the same row, so VoiceOver's focus on the row stays.
    ///
    /// VoiceOver reads it as the row, "Wireless earbuds, in Audio, suggestion", and never the photo, loading, loaded
    /// or failed. It writes what the row writes under "ui.search-suggestion-row", never its words or scope; the
    /// photo's load writes what every ``LoadedImage``'s does under "ui.loaded-image", never the reference in the
    /// clear.
    ///
    /// - Made of: the ``SearchSuggestionRow``, laid out with a ``LoadedImage`` in its symbol's place, through
    ///   `\.imageLoader`.
    /// - Used by: an app's search suggestions for products, places and people.
    ///
    /// - Parameter reference: The photo to load; nil for none, which keeps the kind's symbol.
    public func photo(_ reference: ImageReference?) -> some View {
        SearchSuggestionPhotoRow(row: self, reference: reference)
    }
}

/// A search suggestion with a photo in place of its kind's symbol, as `photo(_:)` on ``SearchSuggestionRow`` draws
/// it: the photo in a square the theme sizes, hidden from VoiceOver, and the symbol until there's one.
struct SearchSuggestionPhotoRow: View {
    /// The row the photo leads.
    let row: SearchSuggestionRow
    /// The photo to load; nil for none.
    let reference: ImageReference?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let side = SearchSuggestionRowLook.photoSide(in: theme)
        // Inside the row's button: a failed load shows the placeholder alone, so the row keeps every tap.
        row.laidOut(photo: reference.map { reference in
            LoadedImage(reference, failure: .placeholder)
                .frame(width: side, height: side)
                .viewAccessibility(SearchSuggestionRowLook.photoAccessibility)
        })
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
