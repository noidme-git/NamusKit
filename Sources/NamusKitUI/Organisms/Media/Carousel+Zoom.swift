import SwiftUI

/// A carousel's page and its zoom: it tells the page whether it's in view, so a ``ZoomableImage`` on it goes back to
/// fitting once it's off screen, and tells the carousel by the page's identity whether that photo is zoomed in, passing
/// no zoom of its own on: the carousel tells the views around it its page in view's alone.
struct CarouselPageZoom<ID: Hashable>: ViewModifier {
    /// The page's identity.
    let id: ID
    /// Whether the page is in view, as ``CarouselLook/isInView(_:shown:settledPage:)`` says.
    let isInView: Bool

    /// Whether the page's photo is zoomed in, as the photo says.
    @State private var isZoomed = false

    func body(content: Content) -> some View {
        content
            .environment(\.isPageInView, isInView)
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
    /// drag moves its photo. The page the scroll is leaving stays zoomed until it comes to rest off it, and stops
    /// nothing, so a swipe on the page it moves to pages; at rest, no other page is zoomed, as each fits again once
    /// it's off screen, and a page come back to pages until a person zooms it again.
    static func stopsPaging<ID: Hashable>(shown: Int, in ids: [ID], zoomed: Set<ID>) -> Bool {
        ids.indices.contains(shown) && zoomed.contains(ids[shown])
    }

    /// Whether the page at `page` is in view: the selection's page, `shown`, and the one the scroll last came to rest
    /// on, `settledPage`, which stays on screen while the scroll moves from it to the selection's. A page that's
    /// neither is off screen, so its photo goes back to fitting unseen; one the scroll passes on its way already fits.
    static func isInView(_ page: Int, shown: Int, settledPage: Int) -> Bool {
        page == shown || page == settledPage
    }
}
