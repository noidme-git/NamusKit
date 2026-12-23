import SwiftUI

/// A carousel's page, which tells the carousel by its identity whether a ``ZoomableImage`` in it is zoomed in, and
/// passes no zoom of its own on: the carousel tells the views around it its page in view's alone. It doesn't hang on
/// which page is in view, which a lazy stack's pages don't hear change.
struct CarouselPageZoom<ID: Hashable>: ViewModifier {
    /// The page's identity.
    let id: ID

    /// Whether the page's photo is zoomed in, as the photo says.
    @State private var isZoomed = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ZoomedKey.self) { isZoomed = $0 }
            .transformPreference(ZoomedKey.self) { $0 = false }
            .preference(key: CarouselZoomedPagesKey<ID>.self, value: isZoomed ? [id] : [])
    }
}

/// The pages of a carousel whose photos are zoomed in, each by its identity, as its page tells.
struct CarouselZoomedPagesKey<ID: Hashable>: PreferenceKey {
    static var defaultValue: Set<ID> {
        []
    }

    static func reduce(value: inout Set<ID>, nextValue: () -> Set<ID>) {
        value.formUnion(nextValue())
    }
}

extension CarouselLook {
    /// Whether a carousel stops its paging: while the page in view, `shown` among `ids`, is among the `zoomed`, so a
    /// drag moves its photo. The page the scroll is leaving keeps its zoom until it has gone from view, and stops
    /// nothing, so a swipe on the page it moves to pages; one come back to fits, and pages until a person zooms it.
    static func stopsPaging<ID: Hashable>(shown: Int, in ids: [ID], zoomed: Set<ID>) -> Bool {
        ids.indices.contains(shown) && zoomed.contains(ids[shown])
    }
}
