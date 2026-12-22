import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Which items a media viewer's pages hold and how its selection follows them, a viewer with none left, what keys its
/// bottom bar's parts, and a gallery's small pictures full screen.
extension MediaViewerTests {
    @Test("The pages' selection follows the item's place among the app's items both ways, past a view-once item")
    func pageSelection() {
        // The view-once item between the two others is no page: the clip is the second page, and the third item.
        let items = [Self.items[0], Self.items[2], Self.items[1]]
        let pages = MediaViewerPages(items, showing: 0)
        #expect(pages.places == [0, 2])
        #expect(pages.page(showing: 2) == 1)
        #expect(pages.place(of: 1) == 2)
        let shown = HeldValue(0)
        let selection = pages.selection(following: shown.binding)
        selection.wrappedValue = 1
        #expect(shown.value == 2, "a swipe to the second page selects the third item")
        #expect(selection.wrappedValue == 1)
        // Out of range either way: the nearest end.
        #expect(pages.place(of: 9) == 2)
        #expect(pages.page(showing: -3) == 0)
    }

    /// The top bar showed only with an item, so a viewer whose last item went, deleted for everyone or a view-once
    /// photo used up, drew nothing but its background: no way out but VoiceOver's escape.
    @Test("With nothing left to show, the X button alone still closes it")
    func nothingToShow() throws {
        var closed = 0
        let log = ComponentLog()
        let viewer = MediaViewer([], selection: .constant(0)) { closed += 1 }
        let drawn = DrawnAccessibility(viewer.frame(width: 390, height: 700).log(log.log))
        try drawn.activate(named: "Close")
        #expect(closed == 1)
        #expect(log.written.contains(LogCoverageTests.Written(.notice, "dismissed reason=closeButton")))
        #expect(!drawn.applied.contains(MediaViewerLook.detailsAccessibility), "no item, so no author or date")
    }

    /// The bottom bar's buttons were keyed by their position among those offered, so an item that offered fewer moved
    /// one action's button onto another's.
    @Test("Each action's button keeps its identity as items that offer fewer actions come and go")
    func offeredIdentity() {
        let action = { (kind: MediaViewerAction.Kind) in
            MediaViewerAction("Action", kind: kind, systemImage: "circle") { _ in }
        }
        let actions = [action(.share), action(.reply), action(.other), action(.other), action(.delete)]
        let open = MediaViewerLook.offered(actions, on: .open)
        let protected = MediaViewerLook.offered(actions, on: .protected)
        #expect(open.map(\.action.kind) == [.share, .reply, .other, .other, .delete])
        #expect(protected.map(\.action.kind) == [.reply, .other, .other, .delete])
        #expect(Set(open.map(\.id)).count == open.count, "two actions of one kind keep apart")
        #expect(protected.map(\.id) == Array(open.map(\.id).dropFirst()), "each kept action keeps its key")
    }

    /// The caption's "Read more" kept its own state, so a caption shown whole stayed whole on the next item.
    @Test("A caption shown whole stays whole on its own item, and the next item's caption starts cut")
    func captionFollowsItsItem() {
        var captions = MediaViewerCaptionExpansion()
        captions.set(true, for: "beach")
        #expect(captions.isWhole("beach"))
        #expect(!captions.isWhole("clip"), "a swipe to the next item shows its caption cut")
        captions.set(false, for: "clip")
        #expect(captions.isWhole("beach"), "cutting another caption leaves this one as it is")
        captions.set(true, for: "clip")
        #expect(!captions.isWhole("beach"))
        captions.set(false, for: "clip")
        #expect(captions.item == nil)
    }

    /// Full screen, a gallery lost the strip of small pictures it had, and the taps on them went unwritten.
    @Test("A tap on a gallery's small picture shows its item, by its place among the app's items, and is written")
    func thumbnailTap() {
        let log = ComponentLog()
        let items = [Self.items[0], Self.items[2], Self.items[1]]
        let pages = MediaViewerPages(items, showing: 0)
        let shown = HeldValue(0)
        var moves = PositionMoves()
        MediaViewerLook.tapThumbnail(1, of: pages, selection: shown.binding, events: MediaViewerEvents(log: log.log),
                                     moves: &moves)
        #expect(shown.value == 2)
        #expect(moves.count == 1, "the selection haptic plays as the item changes")
        MediaViewerLook.tapThumbnail(1, of: pages, selection: shown.binding, events: MediaViewerEvents(log: log.log),
                                     moves: &moves)
        #expect(moves.count == 1, "the item showing again: no haptic")
        #expect(log.written == [
            LogCoverageTests.Written(.info, "thumbnailTapped index=2"),
            LogCoverageTests.Written(.info, "thumbnailTapped index=2")
        ])
    }

    @Test("A gallery's viewer shows its small pictures in the bottom bar, the one showing selected; another, none")
    func galleryStrip() {
        let photos = [Self.beach, Self.clip]
        let gallery = AppliedAccessibilityReading.values(
            in: MediaViewer(gallery: photos, selection: .constant(1)) {}.frame(width: 390, height: 700)
        )
        func picture(_ index: Int, isSelected: Bool) -> ViewAccessibility {
            let reading = GalleryItemReading(photos[index], stage: .loading, hasLoader: false)
            return ThumbnailStripLook.accessibility(reading, at: index, of: photos.count, isSelected: isSelected)
        }
        #expect(gallery.contains(picture(0, isSelected: false)))
        #expect(gallery.contains(picture(1, isSelected: true)))
        let plain = AppliedAccessibilityReading.values(
            in: MediaViewer(photos.map { MediaViewerItem($0) }, selection: .constant(1)) {}
                .frame(width: 390, height: 700)
        )
        #expect(!plain.contains(picture(1, isSelected: true)))
        let alone = AppliedAccessibilityReading.values(
            in: MediaViewer(gallery: [Self.beach], selection: .constant(0)) {}.frame(width: 390, height: 700)
        )
        #expect(!alone.contains(picture(0, isSelected: true)), "one picture: no strip")
    }
}
