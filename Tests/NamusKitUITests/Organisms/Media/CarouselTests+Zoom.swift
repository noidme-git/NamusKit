#if os(macOS)
import AppKit
#endif
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A carousel's paging and its pages' zoom: the page in view, zoomed in, stops the paging; a photo the scroll leaves is
/// back at fitting once it has gone from view, so a person who comes back finds it whole.
extension CarouselTests {
    /// The rule, by the pages' identities and nothing else: the selection's page decides, so a page still zoomed as
    /// the scroll moves off it never stops a swipe on the page it moves to, and one come back to, at fit, pages.
    @Test("The page in view's zoom alone stops the paging; a page still zoomed as the scroll leaves it stops nothing")
    func pageInViewDecides() {
        let ids = ["one", "two"]
        #expect(CarouselLook.stopsPaging(shown: 0, in: ids, zoomed: ["one"]), "photo 1 in view, zoomed in")
        #expect(!CarouselLook.stopsPaging(shown: 1, in: ids, zoomed: ["one"]), "to photo 2; photo 1 zoomed as it goes")
        #expect(!CarouselLook.stopsPaging(shown: 0, in: ids, zoomed: []), "back on photo 1, which comes back at fit")
        #expect(!CarouselLook.stopsPaging(shown: 2, in: ids, zoomed: ["one", "two"]), "no page in view")
    }

    #if os(macOS)
    /// Apps were told to wrap a carousel in `onZoomChange`, which heard every page the carousel kept: a person zoomed
    /// photo 1, moved to photo 2 with the indicator, and photo 2 couldn't be swiped, as photo 1 was still zoomed.
    ///
    /// What the carousel stops its paging by is read around it: a scroll view gives the views in it its own
    /// `isScrollEnabled`, true, whatever was set on it, so nothing in a page can read whether the pages move.
    @Test("A carousel stops paging by its page in view's zoom alone; a photo leaving view zoomed counts for nothing")
    func zoomInViewStopsPaging() throws {
        let photos = ZoomingWindow(size: CGSize(width: 390, height: 500)) { CarouselTests.twoPhotos($0) }
        defer { photos.close() }
        #expect(!photos.isZoomed, "nothing zoomed: a swipe pages")
        try photos.zoomIn(CarouselTests.photoIDs[0])
        #expect(photos.isZoomed, "the photo in view, zoomed in: a drag moves the photo, not the pages")
        photos.selection.index = 1
        photos.settle { !photos.isZoomed }
        #expect(!photos.isZoomed, "the photo in view fits; the one leaving it zoomed stops nothing")
    }

    /// A person zoomed photo 1, moved to photo 2 with the indicator and came back: photo 1 was still zoomed wherever
    /// the lazy stack had kept its page, and whole only where the stack had let it go.
    ///
    /// The only way off a zoomed photo is the app's move, the indicator or a small picture, since the photo stops a
    /// swipe, and that scroll moves while the photo still shows: it fits again once it has gone from view, off screen.
    /// The window draws that scroll's steps itself, so the photo sees itself go with the display asleep too.
    @Test("A photo left zoomed fits again once it has gone from view, so it comes back whole")
    func comingBackAtFit() throws {
        let photos = ZoomingWindow(size: CGSize(width: 390, height: 500)) { CarouselTests.twoPhotos($0) }
        defer { photos.close() }
        let first = CarouselTests.photoIDs[0]
        try photos.zoomIn(first)
        try photos.slideToNextPageAndBack()
        #expect(photos.fits == [ZoomingWindow.fitted], "photo 1, gone from view, fits again")
        #expect(photos.zoom(of: first) == "100%", "photo 1 comes back whole")
        #expect(!photos.isZoomed, "so a swipe pages again")
    }
    #endif
}

#if os(macOS)
extension CarouselTests {
    /// The identities of ``twoPhotos(_:)``'s photos, which are their words too.
    static let photoIDs = ["one", "two"]

    /// A carousel of two photos, showing the one `selection` says.
    static func twoPhotos(_ selection: Binding<Int>) -> some View {
        Carousel(String("Photos"), photoIDs.map(Page.init), selection: selection) { page in
            ZoomableImage(ImageReference(id: page.id, accessibilityLabel: Text(verbatim: page.id)))
        }
    }
}

/// Which page shows, as an app's model holds it.
@MainActor
@Observable
final class PageSelection {
    var index = 0
}

/// Pages of photos in a window off screen, where they lie in a scroll view as on a phone: a test zooms a photo in as
/// VoiceOver's swipe up does, moves the app's selection or slides the pages itself, and reads each photo's zoom and
/// whether the views around the pages hear one zoomed.
@MainActor
final class ZoomingWindow {
    /// Which page shows, as the app's model holds it.
    let selection = PageSelection()
    /// What the pages wrote, at every level.
    private let log = ComponentLog()
    /// Whether the pages tell the views around them a photo in view is zoomed.
    private let zoomed = HeldValue(false)
    /// The accessibility the drawn views applied, with what runs their actions.
    private let performers = HeldValue<[AppliedAccessibilityActions.Performer]>([])
    private let window: WindowedView
    /// How wide a page is: as wide as the window.
    private let pageWidth: CGFloat

    /// Draws `pages`, given the app's selection, `size` points large, in the solid theme, and lets them settle.
    init<Pages: View>(size: CGSize, pages: (Binding<Int>) -> Pages) {
        pageWidth = size.width
        let selection = selection
        let zoomed = zoomed
        let performers = performers
        let view = pages(Binding { selection.index } set: { selection.index = $0 })
            .frame(width: size.width, height: size.height)
            .onPreferenceChange(ZoomedKey.self) { zoomed.value = $0 }
            .log(log.log)
            .theme(.solid)
            .overlayPreferenceValue(AppliedAccessibilityActions.self) { found -> Color in
                performers.value = found
                return Color.clear
            }
        window = WindowedView(host: NSHostingView(rootView: view), size: size)
    }

    /// Whether the views around the pages hear a photo in view zoomed in, which stops the paging.
    var isZoomed: Bool {
        zoomed.value
    }

    /// How far the photo read by `label` is zoomed, as VoiceOver reads its value, "100%" fitting; nil while it isn't
    /// drawn.
    func zoom(of label: String) -> String? {
        photo(label).flatMap { AccessibilityWords($0.accessibility).value }
    }

    /// Zooms the photo read by `label` in a step, as VoiceOver's swipe up does, and waits until the pages say so.
    func zoomIn(_ label: String) throws {
        let photo = try #require(photo(label))
        photo.perform(try #require(photo.accessibility.adjustment).increment)
        settle { self.isZoomed }
        try #require(isZoomed, "the photo zoomed in")
    }

    /// What a photo writes as it goes back to fitting once it has gone from view.
    static let fitted = "fitted reason=leftView"

    /// The photos put back to fitting once gone from view, as they wrote them, in turn: ``fitted`` for each.
    var fits: [String] {
        log.sink.entries.filter { $0.category == ZoomableImageEvents.category && $0.message == Self.fitted }
            .map(\.message)
    }

    /// Slides the pages a page along and back, a step at a time, as the frames of the app's move to the next page and
    /// back draw them: the photo in view goes from view and comes back. The window lays each step out itself, so it
    /// needs no frames from the display, which gives none while it's asleep: the system then jumps the scroll to its
    /// end, and the lazy stack lets the photo go in that one drawing, before it sees itself leave.
    func slideToNextPageAndBack() throws {
        try #require(window.slideScroll(by: CGVector(dx: pageWidth, dy: 0)), "the pages lie in a scroll view")
    }

    /// Turns the window's run loop until `isDone`: each wait is for what must happen, so it may take far longer than
    /// it needs under load, and ends once it holds. Without `isDone`, the settle window: a wait for what mustn't.
    func settle(until isDone: (() -> Bool)? = nil) {
        if let isDone {
            window.settle(turns: WindowedView.turnsUntilDone, until: isDone)
        } else {
            window.settle()
        }
    }

    /// Takes the pages out of their window.
    func close() {
        window.close()
    }

    /// The adjustable photo read by `label`, as drawn.
    private func photo(_ label: String) -> AppliedAccessibilityActions.Performer? {
        performers.value.first { performer in
            performer.accessibility.adjustment != nil
                && AccessibilityWords(performer.accessibility).label?.hasPrefix(label) == true
        }
    }
}
#endif
