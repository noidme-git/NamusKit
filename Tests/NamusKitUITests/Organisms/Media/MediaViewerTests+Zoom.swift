#if os(macOS)
import AppKit
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A viewer in a window, where its pages lie in a scroll view that keeps the page beside the one showing, as a phone's
/// does: a photo zoomed in, then left with a tap on a small picture, stays zoomed beside the next.
extension MediaViewerTests {
    /// The viewer stopped paging while any page it kept was zoomed, so the photo after one left zoomed couldn't be
    /// swiped from until the person went back and zoomed out.
    @Test("The viewer's pages stop for the photo showing, zoomed in; one left zoomed beside it stops none")
    func zoomBesideTheOneShowing() throws {
        let selection = ViewerSelection()
        let zoomed = HeldValue(false)
        let performers = HeldValue<[AppliedAccessibilityActions.Performer]>([])
        let viewer = TwoPhotos(selection: selection)
            .frame(width: 390, height: 700)
            // What the viewer's carousel stops its paging by: the zoom of its page in view alone.
            .onPreferenceChange(ZoomedKey.self) { zoomed.value = $0 }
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
        // Each wait is for what must happen, so it may take far longer than it needs under load: it ends once it holds.
        window.settle(turns: WindowedView.turnsUntilDone) { zoomed.value }
        #expect(zoomed.value, "the first photo, showing, zoomed in")
        selection.index = 1
        window.settle(turns: WindowedView.turnsUntilDone) { !zoomed.value }
        #expect(!zoomed.value, "the second photo shows; the first, zoomed beside it, stops nothing")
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
