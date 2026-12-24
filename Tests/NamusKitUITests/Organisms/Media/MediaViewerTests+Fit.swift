#if os(macOS)
import SwiftUI
import Testing
@testable import NamusKitUI

/// A viewer's photos come back whole: each is a ``ZoomableImage`` on a ``Carousel``'s page, so a photo zoomed in, then
/// left as the app moves the selection, as a tap on the next small picture does, fits again once it has gone from view.
extension MediaViewerTests {
    /// A photo zoomed in, left and come back to in the viewer was still zoomed wherever its page was still kept.
    @Test("A photo left zoomed in the viewer comes back at fitting, so a swipe pages again")
    func comingBackAtFit() throws {
        let photos = ZoomingWindow(size: CGSize(width: 390, height: 700)) { selection in
            MediaViewer(Self.twoPhotos, selection: selection, onDismiss: {})
        }
        defer { photos.close() }
        try photos.zoomIn("one")
        photos.selection.index = 1
        photos.settle { photos.hasSettled(on: 1) && photos.restsAndFits.contains(ZoomingWindow.fitted) }
        #expect(photos.restsAndFits.contains(ZoomingWindow.fitted), "the first photo, gone from view, fits again")
        photos.selection.index = 0
        photos.settle { photos.hasSettled(on: 0) && photos.zoom(of: "one") == "100%" }
        #expect(photos.zoom(of: "one") == "100%", "the first photo comes back whole")
        #expect(!photos.isZoomed, "so a swipe pages again")
    }

    /// Two photos, each read by its identity.
    private static let twoPhotos = ["one", "two"].map { id in
        MediaViewerItem(GalleryItem(id: id, image: ImageReference(id: id, accessibilityLabel: Text(verbatim: id))))
    }
}
#endif
