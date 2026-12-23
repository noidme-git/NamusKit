#if os(macOS)
import AppKit
#endif
import SwiftUI
import Testing
@testable import NamusKitUI

/// A carousel's paging and its pages' zoom: the page in view, zoomed in, stops the paging, and a photo left zoomed
/// beside it, as a phone's scroll view keeps the page beside the one showing, stops nothing.
extension CarouselTests {
    /// The rule, by the pages' identities and nothing else: whichever page is in view decides, so a person who comes
    /// back to a photo still zoomed in drags the photo, not the pages, and one that came back at fit pages again.
    @Test("The page in view's zoom alone stops the paging, whichever page was in view before it")
    func pageInViewDecides() {
        let ids = ["one", "two"]
        #expect(CarouselLook.stopsPaging(shown: 0, in: ids, zoomed: ["one"]), "photo 1 in view, zoomed in")
        #expect(!CarouselLook.stopsPaging(shown: 1, in: ids, zoomed: ["one"]), "photo 2 in view; photo 1 left zoomed")
        #expect(!CarouselLook.stopsPaging(shown: 0, in: ids, zoomed: []), "back on photo 1, come back at fit")
        #expect(!CarouselLook.stopsPaging(shown: 2, in: ids, zoomed: ["one", "two"]), "no page in view")
    }

    #if os(macOS)
    /// Apps were told to wrap a carousel in `onZoomChange`, which heard every page the carousel kept: a person zoomed
    /// photo 1, moved to photo 2 with the indicator, and photo 2 couldn't be swiped, as photo 1 was still zoomed.
    ///
    /// What the carousel stops its paging by is read around it: a scroll view gives the views in it its own
    /// `isScrollEnabled`, true, whatever was set on it, so nothing in a page can read whether the pages move. Coming
    /// back to photo 1 is checked by the rule alone: whether the lazy stack still holds photo 1, and so its zoom, once
    /// photo 2 shows is the stack's to decide, and in a window off screen it drops it at once.
    @Test("A carousel stops paging by its page in view's zoom alone; a photo left zoomed beside it counts for nothing")
    func zoomInViewStopsPaging() throws {
        let selection = PhotoSelection()
        let zoomed = HeldValue(false)
        let performers = HeldValue<[AppliedAccessibilityActions.Performer]>([])
        let photos = TwoPhotos(selection: selection)
            .frame(width: 390, height: 500)
            .onPreferenceChange(ZoomedKey.self) { zoomed.value = $0 }
            .theme(.solid)
            .overlayPreferenceValue(AppliedAccessibilityActions.self) { found -> Color in
                performers.value = found
                return Color.clear
            }
        let window = WindowedView(host: NSHostingView(rootView: photos), size: CGSize(width: 390, height: 500))
        defer { window.close() }
        #expect(!zoomed.value, "nothing zoomed: a swipe pages")
        let first = try #require(performers.value.first { performer in
            performer.accessibility.adjustment != nil
                && AccessibilityWords(performer.accessibility).label?.hasPrefix(TwoPhotos.ids[0]) == true
        })
        first.perform(try #require(first.accessibility.adjustment).increment)
        // Each wait is for what must happen, so it may take far longer than it needs under load: it ends once it holds.
        window.settle(turns: WindowedView.turnsUntilDone) { zoomed.value }
        #expect(zoomed.value, "the photo in view, zoomed in: a drag moves the photo, not the pages")
        selection.index = 1
        window.settle(turns: WindowedView.turnsUntilDone) { !zoomed.value }
        #expect(!zoomed.value, "the photo in view fits; the one left zoomed beside it stops nothing")
    }
    #endif
}

#if os(macOS)
/// Which photo shows, as an app's model holds it.
@MainActor
@Observable
private final class PhotoSelection {
    var index = 0
}

/// A carousel of two photos, showing the one its selection says.
private struct TwoPhotos: View {
    static let ids = ["one", "two"]

    let selection: PhotoSelection

    var body: some View {
        Carousel(
            String("Photos"),
            Self.ids.map(CarouselTests.Page.init),
            selection: Binding { selection.index } set: { selection.index = $0 }
        ) { page in
            ZoomableImage(ImageReference(id: page.id, accessibilityLabel: Text(verbatim: page.id)))
        }
    }
}
#endif
