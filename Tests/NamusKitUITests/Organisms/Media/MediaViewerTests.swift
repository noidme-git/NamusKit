import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaViewerTests {
    static let date = Date(timeIntervalSince1970: 1_796_000_000)
    static let beach = GalleryItem(
        id: "beach",
        image: ImageReference(id: "beach", accessibilityLabel: Text(verbatim: "A beach"))
    )
    static let clip = GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42)))
    static let secret = GalleryItem(id: "secret", image: ImageReference(id: "secret"))

    static let items = [
        MediaViewerItem(
            Self.beach,
            author: Text(verbatim: "Asha"),
            date: Self.date,
            caption: Text(verbatim: "Low tide")
        ),
        MediaViewerItem(Self.clip, author: Text(verbatim: "Ravi"), date: Self.date),
        MediaViewerItem(Self.secret, access: .viewOnce)
    ]

    /// The identifiers of the items the pages hold while the item at `selection` among `items` shows.
    static func pages(_ items: [MediaViewerItem] = items, showing selection: Int) -> [String] {
        MediaViewerPages(items, showing: selection).places.map { items[$0].id }
    }

    /// The pages held every item while an open one showed, so a swipe reached a view-once item the app hadn't opened.
    @Test("A view-once item shows alone, and is never a swipe away from another, which shows among the rest")
    func pages() {
        #expect(Self.pages(showing: 0) == ["beach", "clip"])
        #expect(Self.pages(showing: 1) == ["beach", "clip"])
        #expect(Self.pages(showing: 2) == ["secret"])
        // A selection outside the items shows the nearest end, as the pages do.
        #expect(Self.pages(showing: 9) == ["secret"])
        #expect(MediaViewerPages([], showing: 0).places.isEmpty)
    }

    @Test("A protected or view-once item offers no action that takes it out of the app", arguments: [
        (MediaViewerItem.Access.open, [MediaViewerAction.Kind.share, .save, .forward, .reply, .delete, .other]),
        (.protected, [.reply, .delete, .other]),
        (.viewOnce, [.reply, .delete, .other])
    ])
    func offered(access: MediaViewerItem.Access, kinds: [MediaViewerAction.Kind]) {
        #expect(MediaViewerAction.Kind.allCases.filter { MediaViewerLook.offers($0, on: access) } == kinds)
    }

    @Test("A tap on the media hides the chrome and shows it again, never under VoiceOver or Switch Control")
    func chrome() {
        let log = ComponentLog()
        let events = MediaViewerEvents(log: log.log)
        let shown = HeldValue(true)
        MediaViewerLook.toggleChrome(shown.binding, assistiveTechnologyRuns: false, events: events)
        #expect(shown.value == false)
        MediaViewerLook.toggleChrome(shown.binding, assistiveTechnologyRuns: false, events: events)
        #expect(shown.value == true)
        MediaViewerLook.toggleChrome(shown.binding, assistiveTechnologyRuns: true, events: events)
        #expect(shown.value == true, "VoiceOver needs the chrome on screen to reach it")
        #expect(MediaViewerLook.showsChrome(false, assistiveTechnologyRuns: true, isEmpty: false))
        #expect(!MediaViewerLook.showsChrome(false, assistiveTechnologyRuns: false, isEmpty: false))
        #expect(
            MediaViewerLook.showsChrome(false, assistiveTechnologyRuns: false, isEmpty: true),
            "with nothing left to show, no picture takes the tap that shows them again"
        )
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chromeToggled shown=false"),
            LogCoverageTests.Written(.info, "chromeToggled shown=true")
        ])
    }

    @Test("An action runs with the index of the item showing, and the log writes its kind, never the item")
    func actions() {
        let log = ComponentLog()
        var ran: [Int] = []
        let share = MediaViewerAction("Share", kind: .share, systemImage: "square.and.arrow.up") { ran.append($0) }
        MediaViewerLook.tap(share, index: 1, events: MediaViewerEvents(log: log.log))
        #expect(ran == [1])
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped kind=share index=1")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("clip") })
    }

    @Test("It writes that it showed, each page it rests on, and how it closed")
    func logs() {
        let log = ComponentLog()
        let events = MediaViewerEvents(log: log.log)
        var closed = 0
        events.shown(index: 0, count: 3)
        events.page(index: 1)
        MediaViewerLook.dismiss(.closeButton, events: events) { closed += 1 }
        MediaViewerLook.dismiss(.picture, events: events) { closed += 1 }
        MediaViewerLook.dismiss(.escape, events: events) { closed += 1 }
        #expect(closed == 3)
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "shown index=0 count=3"),
            LogCoverageTests.Written(.debug, "page index=1"),
            LogCoverageTests.Written(.notice, "dismissed reason=closeButton"),
            LogCoverageTests.Written(.notice, "dismissed reason=picture"),
            LogCoverageTests.Written(.notice, "dismissed reason=escape")
        ])
    }

    @Test("Drawn, the X button is there, and VoiceOver's escape closes it from anywhere in it")
    func drawn() throws {
        var closed = 0
        let log = ComponentLog()
        let viewer = MediaViewer(Self.items, selection: .constant(0)) { closed += 1 }
        let drawn = DrawnAccessibility(viewer.frame(width: 390, height: 700).log(log.log))
        #expect(drawn.applied.contains(ButtonChromeLook.labelAccessibility), "the X button")
        #expect(drawn.applied.contains(MediaViewerLook.accessibility))
        #expect(drawn.applied.contains(MediaViewerLook.detailsAccessibility), "who sent it and when, as one")
        try drawn.escape()
        #expect(closed == 1)
        #expect(log.written.contains(LogCoverageTests.Written(.notice, "dismissed reason=escape")))
    }

    @Test("A page is the app's player for a video, where it gave one, and else the picture to zoom into")
    func page() {
        let marker = ViewAccessibility.reading(.given(Text(verbatim: "The app's player")))
        // Drawn with no loader, each page's picture reads as its own item's, still loading.
        func zoomable(_ item: MediaViewerItem) -> ViewAccessibility {
            let picture = LoadedImageReading(.loading, of: item.media.image, hasLoader: false)
            return ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: picture)
        }
        func drawn(_ item: MediaViewerItem, playsVideo: Bool) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(
                in: MediaViewerPage(item: item, playsVideo: playsVideo, video: { _ in
                    Color.clear.viewAccessibility(marker)
                }, close: {}, tap: {})
                .frame(width: 390, height: 600)
            )
        }
        let clip = drawn(Self.items[1], playsVideo: true)
        #expect(clip.contains(marker))
        #expect(!clip.contains(zoomable(Self.items[1])))
        // Without the app's player, a video's frame is a photo.
        let frame = drawn(Self.items[1], playsVideo: false)
        #expect(!frame.contains(marker))
        #expect(frame.contains(zoomable(Self.items[1])))
        let photo = drawn(Self.items[0], playsVideo: true)
        #expect(!photo.contains(marker))
        #expect(photo.contains(zoomable(Self.items[0])))
    }

    /// The page asked only whether the item was a video, so a hidden video, one the person may not see yet, went to
    /// the app's player.
    @Test("A hidden video never goes to the app's player: it shows as a hidden picture, read as Hidden")
    func hiddenVideo() {
        let marker = ViewAccessibility.reading(.given(Text(verbatim: "The app's player")))
        let hidden = MediaViewerItem(GalleryItem(id: "hidden", image: nil, kind: .video(length: .seconds(42))))
        let applied = AppliedAccessibilityReading.values(
            in: MediaViewerPage(item: hidden, playsVideo: true, video: { _ in
                Color.clear.viewAccessibility(marker)
            }, close: {}, tap: {})
            .frame(width: 390, height: 600)
        )
        #expect(!applied.contains(marker))
        let picture = LoadedImageReading(.loading, of: nil, hasLoader: false)
        let zoomable = ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: picture)
        #expect(applied.contains(zoomable))
        #expect(AccessibilityWords(zoomable).label?.contains("Hidden") == true)
    }

    /// The viewer's background kept inside the safe area, so the presenter's own background showed as a band at the
    /// status bar and another at the home indicator, of another colour where the theme tints its surfaces.
    @Test("Its background reaches the screen's edges, under the status bar and the home indicator")
    func fillsScreen() throws {
        // No caption and no actions: no bottom bar reaches the bottom edge in the background's place.
        let viewer = MediaViewer([MediaViewerItem(Self.secret)], selection: .constant(0)) {}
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

    @Test("A swipe down on the picture, or its own escape, closes the viewer")
    func pictureCloses() throws {
        var closed = 0
        let drawn = DrawnAccessibility(
            MediaViewerPage(item: Self.items[0], playsVideo: false, video: { _ in EmptyView() }, close: {
                closed += 1
            }, tap: {})
            .frame(width: 390, height: 600)
        )
        try drawn.escape()
        #expect(closed == 1)
    }

    @Test("A photo zoomed in tells the viewer, which stops paging so a drag moves the photo")
    func zoomStopsPaging() async throws {
        let heard = HeldValue<[Bool]>([])
        let drawn = DrawnAccessibility(
            ZoomableImage(Self.beach.image)
                .frame(width: 300, height: 400)
                .onZoomChange { heard.value.append($0) }
        )
        try drawn.adjust(.increment)
        for _ in 0..<20 where heard.value.last != true {
            await Task.yield()
            drawn.redraw()
        }
        #expect(heard.value.last == true)
        try drawn.adjust(.decrement)
        for _ in 0..<20 where heard.value.last != false {
            await Task.yield()
            drawn.redraw()
        }
        #expect(heard.value.last == false)
    }

    @Test("Its bars' room comes from its tokens: the theme's small space by default, scaled by density")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = MediaViewerMetrics(MediaViewerTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.small)
        let custom = MediaViewerMetrics(MediaViewerTokens(padding: 6, spacing: 10), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(MediaViewerTokens().overridden(by: MediaViewerTokens(padding: 4)) == MediaViewerTokens(padding: 4))
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Full screen, the theme's shadow under a bar falls past the screen's edge: the room around keeps it in view.
        try ComponentDirection.expectDraws(
            MediaViewer(Self.items, selection: .constant(0)) {}.padding(20),
            width: 390,
            height: 700,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size its bars stay inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(size: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            MediaViewer(Self.items, selection: .constant(0)) {}.padding(20).frame(height: 640),
            textSize: size,
            width: ComponentScripts.narrowWidth
        )
    }
}
