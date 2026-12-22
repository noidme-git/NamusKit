#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import NamusKitUI

/// A viewer in a window, where its pages lie in a scroll view that keeps the page beside the one showing, as a phone's
/// does: a photo zoomed in, then left with a tap on a small picture, stays zoomed beside the next.
extension MediaViewerTests {
    /// The viewer stopped paging while any page it kept was zoomed, so the photo after one left zoomed couldn't be
    /// swiped from until the person went back and zoomed out.
    @Test("Each page tells the viewer its photo's zoom by its item; one left zoomed beside the one showing stops none")
    func zoomBesideTheOneShowing() throws {
        let selection = ViewerSelection()
        let zoomed = HeldValue<Set<MediaViewerItem.ID>>([])
        let performers = HeldValue<[AppliedAccessibilityActions.Performer]>([])
        let viewer = TwoPhotos(selection: selection)
            .frame(width: 390, height: 700)
            .onPreferenceChange(ZoomedItemsKey.self) { zoomed.value = $0 }
            .theme(.solid)
            .overlayPreferenceValue(AppliedAccessibilityActions.self) { found -> Color in
                performers.value = found
                return Color.clear
            }
        let host = NSHostingView(rootView: viewer)
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 700))
        defer { window.close() }
        let photo = try #require(performers.value.first {
            $0.accessibility.adjustment != nil && $0.accessibility.escape != nil
        })
        photo.perform(try #require(photo.accessibility.adjustment).increment)
        window.settle { zoomed.value == ["one"] }
        #expect(zoomed.value == ["one"], "the first photo, zoomed in, by its item")
        #expect(MediaViewerLook.isZoomed("one", among: zoomed.value))
        selection.index = 1
        // The settle window: as long as a scroll view takes to scroll where it's asked, and more.
        window.settle()
        #expect(!MediaViewerLook.isZoomed(TwoPhotos.items[selection.index].id, among: zoomed.value))
    }

    @Test("Only the photo showing, zoomed in, stops the paging; one left zoomed beside it stops nothing")
    func zoomShowing() {
        #expect(MediaViewerLook.isZoomed("one", among: ["one"]))
        #expect(!MediaViewerLook.isZoomed("two", among: ["one"]), "the photo left zoomed beside it")
        #expect(!MediaViewerLook.isZoomed(nil, among: ["one"]), "none left to show")
        let zoomed: Set<MediaViewerItem.ID> = ["one"]
        #expect(!MediaViewerLook.pagesMove(isZoomed: MediaViewerLook.isZoomed("one", among: zoomed), showing: .picture))
        #expect(MediaViewerLook.pagesMove(isZoomed: MediaViewerLook.isZoomed("two", among: zoomed), showing: .picture))
    }
}

/// Which of the viewer's items shows, as an app's model holds it.
@MainActor
@Observable
private final class ViewerSelection {
    var index = 0
}

/// A viewer of two photos, showing the one its selection says.
private struct TwoPhotos: View {
    static let items = ["one", "two"].map { id in
        MediaViewerItem(GalleryItem(id: id, image: ImageReference(id: id, accessibilityLabel: Text(verbatim: id))))
    }

    let selection: ViewerSelection

    var body: some View {
        MediaViewer(Self.items, selection: Binding { selection.index } set: { selection.index = $0 }, onDismiss: {})
    }
}
#endif
