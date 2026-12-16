import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ProductGalleryTests {
    static let front = GalleryItem(
        id: "front",
        image: ImageReference(id: "front", accessibilityLabel: Text(verbatim: "Front of the shoe"))
    )
    static let side = GalleryItem(id: "side", image: ImageReference(id: "side"))
    static let clip = GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42)))
    static let items = [front, side, clip]

    /// A hidden video, drawn with a lock and read as hidden, asked the app to play it, so an app that played the
    /// index it was given played a video the kit showed as hidden.
    @Test("A photo opens full screen; a video plays where the app plays it, else its frame; a hidden one never plays")
    func opening() {
        #expect(Self.front.opening(canPlayVideo: true) == .showFullScreen)
        #expect(Self.clip.opening(canPlayVideo: true) == .playVideo)
        #expect(Self.clip.opening(canPlayVideo: false) == .showFullScreen)
        let hidden = GalleryItem(id: "v", image: nil, kind: .video(length: .seconds(30)))
        #expect(hidden.opening(canPlayVideo: true) == .showFullScreen, "with its lock, as a hidden photo opens")
        #expect(hidden.opening(canPlayVideo: false) == .showFullScreen)
    }

    /// No test went through the gallery's own opening: the item's index among the pictures, and the choice between
    /// the app's player and full screen. The offscreen drawing doesn't build a carousel's lazy pages, so the test
    /// runs the step each page's tap runs.
    @Test("A page's tap plays a video through the app by its index, or shows the photos full screen from it, written")
    func openingAPage() {
        let log = ComponentLog()
        let events = ProductGalleryEvents(log: log.log)
        var played: [Int] = []
        var shown = 0
        let play: (Int) -> Void = { played.append($0) }
        // A video, where the app plays videos: the app plays it, by its place among the pictures.
        ProductGalleryLook.open(Self.clip, in: Self.items, onPlayVideo: play, events: events) { shown += 1 }
        #expect(played == [2])
        #expect(shown == 0)
        // The same video where the app plays none: its frame shows full screen, as a photo does.
        ProductGalleryLook.open(Self.clip, in: Self.items, onPlayVideo: nil, events: events) { shown += 1 }
        // A photo shows full screen, even where the app plays videos.
        ProductGalleryLook.open(Self.side, in: Self.items, onPlayVideo: play, events: events) { shown += 1 }
        #expect(played == [2])
        #expect(shown == 2)
        // A page whose item the app has just taken away opens nothing.
        ProductGalleryLook.open(Self.locked, in: Self.items, onPlayVideo: play, events: events) { shown += 1 }
        #expect(played == [2])
        #expect(shown == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "videoTapped index=2"),
            LogCoverageTests.Written(.notice, "fullScreenShown index=2"),
            LogCoverageTests.Written(.notice, "fullScreenShown index=1")
        ])
    }

    @Test("A small picture's tap shows that picture, written at info by index, never its identifier")
    func thumbnailTap() {
        let log = ComponentLog()
        let selection = HeldValue(0)
        var moves = PositionMoves()
        let events = ProductGalleryEvents(log: log.log)
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: events, moves: &moves)
        #expect(selection.value == 2)
        // The picture showing, tapped again, stays, and the tap is still written.
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: events, moves: &moves)
        #expect(selection.value == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "thumbnailTapped index=2"),
            LogCoverageTests.Written(.info, "thumbnailTapped index=2")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("clip") })
    }

    /// A tap on an indicator's dot played the selection haptic, and a tap on a small picture, the same choice of
    /// page, played nothing.
    @Test("A small picture that changes the page plays the selection haptic, as the indicator's dots do; no other move")
    func stripHaptic() {
        let selection = HeldValue(0)
        var moves = PositionMoves()
        let events = ProductGalleryEvents(log: .disabled)
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: events, moves: &moves)
        #expect(moves.count == 1)
        // The picture showing, tapped again, changes nothing, so nothing plays.
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: events, moves: &moves)
        #expect(moves.count == 1)
        // A swipe of the pages, or the app, moves the page: the strip's haptic stays still.
        selection.value = 0
        #expect(moves.count == 1)
        ProductGalleryLook.tapThumbnail(1, selection: selection.binding, events: events, moves: &moves)
        #expect(moves.count == 2)
    }

    @Test("Opening full screen, closing it and asking for a video are written by index")
    func events() {
        let log = ComponentLog()
        let events = ProductGalleryEvents(log: log.log)
        events.fullScreenShown(index: 1)
        events.fullScreenDismissed()
        events.videoTapped(index: 2)
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "fullScreenShown index=1"),
            LogCoverageTests.Written(.notice, "fullScreenDismissed"),
            LogCoverageTests.Written(.info, "videoTapped index=2")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == ProductGalleryEvents.category })
    }

    /// A picture the person may not see yet: the app gives no image, and the gallery shows a lock.
    static let locked = GalleryItem(id: "locked", image: nil)

    /// How `item` reads as drawn in the tests, where there's no loader: by its image's label alone, or as hidden.
    static func reading(_ item: GalleryItem) -> GalleryItemReading {
        GalleryItemReading(item, stage: .loading, hasLoader: false)
    }

    /// The strip read each picture by its image's label in place of its kind, and never said a locked one was hidden,
    /// while the page read "Photo" with the label and "Hidden": one picture, two readings.
    @Test("A small picture reads as its page does, by its kind, label, state and length, then its place among them")
    func stripWords() {
        let labelled = ThumbnailStripLook.accessibility(Self.reading(Self.front), at: 0, of: 3, isSelected: true)
        #expect(AccessibilityWords(labelled).label == "Photo")
        #expect(AccessibilityWords(labelled).value == "Front of the shoe, 1 of 3")
        #expect(labelled.traits.contains(.isSelected))
        #expect(labelled.traits.contains(.isButton))
        #expect(labelled.activation != nil)
        let photo = ThumbnailStripLook.accessibility(Self.reading(Self.side), at: 1, of: 3, isSelected: false)
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(AccessibilityWords(photo).value == "2 of 3")
        #expect(!photo.traits.contains(.isSelected))
        let video = ThumbnailStripLook.accessibility(Self.reading(Self.clip), at: 2, of: 3, isSelected: false)
        #expect(AccessibilityWords(video).label == "Video")
        #expect(AccessibilityWords(video).value == "42 seconds, 3 of 3")
        // A locked picture says so, where it shows a lock, and never what it shows.
        let locked = ThumbnailStripLook.accessibility(Self.reading(Self.locked), at: 1, of: 3, isSelected: false)
        #expect(AccessibilityWords(locked).label == "Photo")
        #expect(AccessibilityWords(locked).value == "Hidden, 2 of 3")
    }

    @Test("A small picture whose load failed reads so, and Try Again loads it again, as a page's picture does")
    func stripFailure() {
        let failed = GalleryItemReading(Self.front, stage: .failed, hasLoader: true)
        let strip = ThumbnailStripLook.accessibility(failed, at: 0, of: 3, isSelected: false)
        #expect(AccessibilityWords(strip).value == "Front of the shoe, Couldn't load, 1 of 3")
        let tryAgain = ViewAccessibility.NamedAction(.kit(KitWords.tryAgain), runs: ThumbnailStripLook.Action.retry)
        #expect(strip.actions == [tryAgain])
        let page = MediaThumbnailLook.accessibility(kind: .photo, picture: failed.picture)
        #expect(AccessibilityWords(page).value == "Front of the shoe, Couldn't load")
    }

    @Test("The pages are a group named Photos, and each small picture reads as its own button")
    func drawnReading() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductGallery(Self.items, selection: .constant(1)).frame(width: 320, height: 420)
        )
        #expect(applied.contains(CarouselLook.accessibility(title: Text(ProductGalleryLook.titleWords))))
        #expect(applied.contains(
            ThumbnailStripLook.accessibility(Self.reading(Self.side), at: 1, of: 3, isSelected: true)
        ))
        #expect(applied.contains(
            ThumbnailStripLook.accessibility(Self.reading(Self.front), at: 0, of: 3, isSelected: false)
        ))
        // One picture has no strip.
        let single = AppliedAccessibilityReading.values(
            in: ProductGallery([Self.front], selection: .constant(0)).frame(width: 320, height: 420)
        )
        #expect(!single.contains(
            ThumbnailStripLook.accessibility(Self.reading(Self.front), at: 0, of: 1, isSelected: true)
        ))
    }

    @Test("Drawn, a labelled picture and a locked one read alike on their page and on the strip")
    func drawnLabelledAndLocked() {
        let items = [Self.front, Self.locked]
        let applied = AppliedAccessibilityReading.values(
            in: ProductGallery(items, selection: .constant(1)).frame(width: 320, height: 420)
        )
        let front = ThumbnailStripLook.accessibility(Self.reading(Self.front), at: 0, of: 2, isSelected: false)
        #expect(AccessibilityWords(front).value == "Front of the shoe, 1 of 2")
        #expect(applied.contains(front))
        let locked = ThumbnailStripLook.accessibility(Self.reading(Self.locked), at: 1, of: 2, isSelected: true)
        #expect(AccessibilityWords(locked).value == "Hidden, 2 of 2")
        #expect(applied.contains(locked))
        // The page reads the same words, the kind first: the one rule both draw from.
        let page = MediaThumbnailLook.accessibility(kind: .photo, picture: Self.reading(Self.locked).picture)
        #expect(AccessibilityWords(page).label == "Photo")
        #expect(AccessibilityWords(page).value == "Hidden")
    }

    @Test("VoiceOver's activation of a small picture shows it, and writes the tap")
    func activateThumbnail() throws {
        let log = ComponentLog()
        let selection = HeldValue(0)
        let drawn = DrawnAccessibility(
            ProductGallery(Self.items, selection: selection.binding)
                .frame(width: 320, height: 420)
                .log(log.log)
        )
        try drawn.activate {
            $0 == ThumbnailStripLook.accessibility(Self.reading(Self.clip), at: 2, of: 3, isSelected: false)
        }
        #expect(selection.value == 2)
        #expect(log.written.contains(LogCoverageTests.Written(.info, "thumbnailTapped index=2")))
    }

    /// The X button is a system button, which the drawing can't press; its action is the same `close`. VoiceOver's
    /// escape closed the viewer only from the picture: from the strip or the X button it went on to the screen around.
    @Test("Full screen, the photo is zoomable, its strip asks for another picture, and VoiceOver's escape closes it")
    func viewer() throws {
        var closed = 0
        var chosen: [Int] = []
        let viewer = GalleryViewer(
            items: Self.items,
            selection: 0,
            thumbnailSide: 44,
            thumbnailSpacing: 4,
            spacing: 8
        ) { index in
            chosen.append(index)
        } close: {
            closed += 1
        }
        let drawn = DrawnAccessibility(viewer.frame(width: 390, height: 700))
        let picture = LoadedImageReading(.loading, of: Self.front.image, hasLoader: false)
        #expect(drawn.applied.contains(ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: picture)))
        // Its strip asks its owner to show another picture, which the owner writes and shows.
        try drawn.activate {
            $0 == ThumbnailStripLook.accessibility(Self.reading(Self.clip), at: 2, of: 3, isSelected: false)
        }
        #expect(chosen == [2])
        try drawn.escape()
        #expect(closed == 1, "from the picture")
        try drawn.escape { $0 == GalleryViewerLook.accessibility }
        #expect(closed == 2, "from anywhere else in the viewer")
    }

    /// The viewer's background kept inside the safe area, so the cover's own background showed as a band at the status
    /// bar and another at the home indicator, of another colour where the theme tints its surfaces.
    @Test("Full screen, the viewer's background reaches the screen's edges, under the status bar and home indicator")
    func viewerFillsScreen() throws {
        let viewer = GalleryViewer(
            items: Self.items,
            selection: 0,
            thumbnailSide: 44,
            thumbnailSpacing: 4,
            spacing: 8
        ) { _ in
        } close: {
        }
        let screen = viewer
            .safeAreaPadding(.top, 47)
            .safeAreaPadding(.bottom, 34)
            .frame(width: 320, height: 480)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let image = try #require(OffscreenDrawing.image(of: screen, scale: 1))
        let pixels = try #require(Pixels(image))
        let middle = pixels.width / 2
        #expect(pixels.colour(column: middle, row: 0).alpha == 255, "under the status bar")
        #expect(pixels.colour(column: middle, row: pixels.height - 1).alpha == 255, "under the home indicator")
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ProductGallery(Self.items, selection: .constant(0)),
            width: 300,
            height: 380,
            family: family,
            direction: direction
        )
    }

    @Test("Its spacing and its small pictures come from its tokens, over the theme's, never under the minimum tap area")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProductGalleryMetrics(ProductGalleryTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.thumbnailSide == ThumbnailStripLook.side(nil, in: theme))
        #expect(standard.thumbnailSide >= HitArea.minimumSize)
        #expect(standard.thumbnailSpacing == theme.spacing.xSmall)
        // A side under the minimum tap area is drawn at it, as the review's photos are: one rule for every strip.
        #expect(ProductGalleryMetrics(ProductGalleryTokens(thumbnailSide: 20), in: theme).thumbnailSide
            == HitArea.minimumSize)
        let custom = ProductGalleryMetrics(
            ProductGalleryTokens(spacing: 12, thumbnailSide: 64, thumbnailSpacing: 6),
            in: theme
        )
        #expect(custom.spacing == TokenSafety.length((12 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSide == TokenSafety.length((64 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSpacing == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
