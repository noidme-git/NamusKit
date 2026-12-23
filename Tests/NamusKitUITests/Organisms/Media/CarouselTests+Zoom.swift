#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import NamusKitUI

/// Photos in a carousel in a window, where its scroll view keeps the page beside the one showing, as a phone's does:
/// a photo zoomed in, then left with the indicator, stays zoomed beside the next.
extension CarouselTests {
    /// Apps were told to wrap a carousel in `onZoomChange`, which heard every page the carousel kept: a person zoomed
    /// photo 1, moved to photo 2 with the indicator, and photo 2 couldn't be swiped, as photo 1 was still zoomed.
    ///
    /// What the carousel stops its paging by is read around it: a scroll view gives the views in it its own
    /// `isScrollEnabled`, true, whatever was set on it, so nothing in a page can read whether the pages move.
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
        window.settle { zoomed.value }
        #expect(zoomed.value, "the photo in view, zoomed in: a drag moves the photo, not the pages")
        selection.index = 1
        // The settle window: as long as a scroll view takes to scroll where it's asked, and more.
        window.settle { !zoomed.value }
        #expect(!zoomed.value, "the photo in view fits; the one left zoomed beside it stops nothing")
        selection.index = 0
        window.settle { zoomed.value }
        #expect(zoomed.value, "back to the photo left zoomed, which stops the pages again")
    }
}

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
