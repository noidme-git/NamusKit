#if os(macOS)
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A photo in a scroll view, zoomed in: once it has gone from view it's back at fitting, so a person who scrolls back
/// finds it whole; while any of it still shows, it keeps its zoom.
extension ZoomableImageTests {
    /// A photo zoomed in, scrolled away from and come back to kept its zoom wherever its scroll view kept it, so
    /// whether a person found it whole hung on a pager's lazy stack.
    @Test("A zoomed picture scrolled wholly out of view is back at fitting, so it shows whole when scrolled back to")
    func goneFromViewFits() throws {
        let offset = HeldValue<CGFloat>(0)
        let photos = ZoomingWindow(size: ScrolledPhotos.size) { ScrolledPhotos(halfSteps: $0, offset: offset) }
        defer { photos.close() }
        try photos.zoomIn("one")
        photos.selection.index = 2
        photos.settle { photos.restsAndFits.contains(ZoomingWindow.fitted) }
        #expect(photos.restsAndFits == [ZoomingWindow.fitted], "written once, as it went")
        photos.selection.index = 0
        photos.settle { offset.value == 0 && photos.zoom(of: "one") == "100%" }
        #expect(photos.zoom(of: "one") == "100%", "scrolled back to, it shows whole")
        #expect(!photos.isZoomed)
    }

    @Test("A zoomed picture half out of view keeps its zoom, as a person still sees it")
    func partlyInViewKeepsZoom() throws {
        let offset = HeldValue<CGFloat>(0)
        let photos = ZoomingWindow(size: ScrolledPhotos.size) { ScrolledPhotos(halfSteps: $0, offset: offset) }
        defer { photos.close() }
        try photos.zoomIn("one")
        photos.selection.index = 1
        photos.settle { offset.value == ScrolledPhotos.size.width / 2 }
        try #require(offset.value == ScrolledPhotos.size.width / 2, "half of it scrolled out")
        photos.settle()
        #expect(photos.zoom(of: "one") == "200%", "it keeps its zoom")
        #expect(photos.restsAndFits.isEmpty, "nothing put back")
    }
}

/// Two photos, "one" and "two", side by side in a bare scroll view as wide as one, scrolled half a photo for each of
/// `halfSteps`, at once, telling `offset` how far it has scrolled.
private struct ScrolledPhotos: View {
    /// How large the scroll view and each photo are.
    static let size = CGSize(width: 300, height: 400)

    @Binding var halfSteps: Int
    let offset: HeldValue<CGFloat>
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(["one", "two"], id: \.self) { label in
                    ZoomableImage(ImageReference(id: label, accessibilityLabel: Text(verbatim: label)))
                        .frame(width: Self.size.width, height: Self.size.height)
                }
            }
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, scrolled in
            offset.value = scrolled
        }
        .onChange(of: halfSteps) { _, steps in
            position.scrollTo(x: CGFloat(steps) * Self.size.width / 2)
        }
    }
}
#endif
