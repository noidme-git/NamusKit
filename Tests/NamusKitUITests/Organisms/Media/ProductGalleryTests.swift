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

    @Test("A photo opens full screen; a video plays where the app can play it, else its frame opens full screen")
    func opening() {
        #expect(ProductGalleryLook.opening(Self.front, canPlayVideo: true) == .showFullScreen)
        #expect(ProductGalleryLook.opening(Self.clip, canPlayVideo: true) == .playVideo)
        #expect(ProductGalleryLook.opening(Self.clip, canPlayVideo: false) == .showFullScreen)
    }

    @Test("A small picture's tap shows that picture, written at info by index, never its identifier")
    func thumbnailTap() {
        let log = ComponentLog()
        let selection = HeldValue(0)
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: ProductGalleryEvents(log: log.log))
        #expect(selection.value == 2)
        // The picture showing, tapped again, stays, and the tap is still written.
        ProductGalleryLook.tapThumbnail(2, selection: selection.binding, events: ProductGalleryEvents(log: log.log))
        #expect(selection.value == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "thumbnailTapped index=2"),
            LogCoverageTests.Written(.info, "thumbnailTapped index=2")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("clip") })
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

    @Test("A small picture reads by its image's label or its kind, with its place, and selected while it's showing")
    func stripWords() {
        let labelled = ThumbnailStripLook.accessibility(Self.front, at: 0, of: 3, isSelected: true)
        #expect(AccessibilityWords(labelled).label == "Front of the shoe")
        #expect(AccessibilityWords(labelled).value == "1 of 3")
        #expect(labelled.traits.contains(.isSelected))
        #expect(labelled.traits.contains(.isButton))
        #expect(labelled.activation != nil)
        let photo = ThumbnailStripLook.accessibility(Self.side, at: 1, of: 3, isSelected: false)
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(!photo.traits.contains(.isSelected))
        let video = ThumbnailStripLook.accessibility(Self.clip, at: 2, of: 3, isSelected: false)
        #expect(AccessibilityWords(video).label == "Video")
        #expect(AccessibilityWords(video).value == "3 of 3")
    }

    @Test("The pages are a group named Photos, and each small picture reads as its own button")
    func drawnReading() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductGallery(Self.items, selection: .constant(1)).frame(width: 320, height: 420)
        )
        #expect(applied.contains(CarouselLook.accessibility(title: Text(ProductGalleryLook.titleWords))))
        #expect(applied.contains(ThumbnailStripLook.accessibility(Self.side, at: 1, of: 3, isSelected: true)))
        #expect(applied.contains(ThumbnailStripLook.accessibility(Self.front, at: 0, of: 3, isSelected: false)))
        // One picture has no strip.
        let single = AppliedAccessibilityReading.values(
            in: ProductGallery([Self.front], selection: .constant(0)).frame(width: 320, height: 420)
        )
        #expect(!single.contains(ThumbnailStripLook.accessibility(Self.front, at: 0, of: 1, isSelected: true)))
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
        try drawn.activate { $0 == ThumbnailStripLook.accessibility(Self.clip, at: 2, of: 3, isSelected: false) }
        #expect(selection.value == 2)
        #expect(log.written.contains(LogCoverageTests.Written(.info, "thumbnailTapped index=2")))
    }

    @Test("Full screen, the photo is zoomable, its X button closes it, and VoiceOver's escape closes it")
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
        try drawn.activate { $0 == ThumbnailStripLook.accessibility(Self.clip, at: 2, of: 3, isSelected: false) }
        #expect(chosen == [2])
        try drawn.escape()
        #expect(closed == 1)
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

    @Test("Its spacing and its small pictures come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProductGalleryMetrics(ProductGalleryTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.thumbnailSide == theme.sizes.controlSide(.large))
        #expect(standard.thumbnailSpacing == theme.spacing.xSmall)
        let custom = ProductGalleryMetrics(
            ProductGalleryTokens(spacing: 12, thumbnailSide: 64, thumbnailSpacing: 6),
            in: theme
        )
        #expect(custom.spacing == TokenSafety.length((12 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSide == TokenSafety.length((64 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSpacing == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
