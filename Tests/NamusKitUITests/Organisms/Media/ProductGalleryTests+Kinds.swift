import SwiftUI
import Testing
@testable import NamusKitUI

/// A gallery's turntable and model items: what opening each does, how they read, the marks on their pictures, what
/// they write, and the turntable full screen in the gallery's viewer.
extension ProductGalleryTests {
    /// The app's words for a turntable, which name it on its tile and full screen.
    static let turntableLabel = Text(verbatim: "360-degree view")
    /// A product turned through eight frames, its tile the first of them.
    static let turntable = GalleryItem(
        id: "spin",
        image: ImageReference(id: "spin-0", accessibilityLabel: Text(verbatim: "The shoe from the front")),
        kind: .turntable(frames: (0..<8).map { ImageReference(id: "spin-\($0)") }, label: turntableLabel)
    )
    /// A model the app opens in its own viewer, its tile a picture of it.
    static let model = GalleryItem(
        id: "room",
        image: ImageReference(id: "room"),
        kind: .model(label: Text(verbatim: "View in your room"))
    )
    /// A photo, then the turntable, then the model.
    static let kinds = [front, turntable, model]

    @Test("A turntable opens full screen; a model in the app where it can, else full screen; hidden, never the app")
    func openingKinds() {
        #expect(Self.turntable.opening(canPlayVideo: true, canOpenModel: true) == .showFullScreen)
        #expect(Self.model.opening(canPlayVideo: true, canOpenModel: true) == .openModel)
        #expect(Self.model.opening(canPlayVideo: true, canOpenModel: false) == .showFullScreen)
        let hidden = GalleryItem(id: "m", image: nil, kind: .model(label: Text(verbatim: "View in your room")))
        #expect(hidden.opening(canPlayVideo: true, canOpenModel: true) == .showFullScreen, "with its lock")
        // A photo or a video is never opened as a model, whatever the app opens.
        #expect(Self.front.opening(canPlayVideo: true, canOpenModel: true) == .showFullScreen)
        #expect(Self.clip.opening(canPlayVideo: true, canOpenModel: true) == .playVideo)
    }

    @Test("A model's tap asks the app to open it by its index, written; a turntable's shows the pictures full screen")
    func openingAModel() {
        let log = ComponentLog()
        let events = ProductGalleryEvents(log: log.log)
        var opened: [Int] = []
        var shown = 0
        let openModel: (Int) -> Void = { opened.append($0) }
        ProductGalleryLook.open(Self.model, in: Self.kinds, onPlayVideo: nil, onOpenModel: openModel, events: events) {
            shown += 1
        }
        #expect(opened == [2])
        #expect(shown == 0)
        ProductGalleryLook.open(
            Self.turntable,
            in: Self.kinds,
            onPlayVideo: nil,
            onOpenModel: openModel,
            events: events
        ) {
            shown += 1
        }
        #expect(opened == [2])
        #expect(shown == 1)
        // Where the app opens no models, a model's picture shows full screen, as a video's frame does.
        ProductGalleryLook.open(Self.model, in: Self.kinds, onPlayVideo: nil, onOpenModel: nil, events: events) {
            shown += 1
        }
        #expect(shown == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "modelTapped index=2"),
            LogCoverageTests.Written(.notice, "fullScreenShown index=1"),
            LogCoverageTests.Written(.notice, "fullScreenShown index=2")
        ])
    }

    @Test("A turntable's and a model's picture read by the app's words, then the picture's own words and its place")
    func kindReadings() {
        let spin = ThumbnailStripLook.accessibility(Self.reading(Self.turntable), at: 1, of: 3, isSelected: false)
        #expect(AccessibilityWords(spin).label == "360-degree view")
        #expect(AccessibilityWords(spin).value == "The shoe from the front, 2 of 3")
        #expect(spin.traits.contains(.isButton))
        let room = ThumbnailStripLook.accessibility(Self.reading(Self.model), at: 2, of: 3, isSelected: false)
        #expect(AccessibilityWords(room).label == "View in your room")
        #expect(AccessibilityWords(room).value == "3 of 3")
        // The page reads it the same way, by the one rule both draw from.
        let page = MediaThumbnailLook.accessibility(
            kind: Self.turntable.kind,
            picture: Self.reading(Self.turntable).picture
        )
        #expect(AccessibilityWords(page).label == "360-degree view")
        #expect(AccessibilityWords(page).value == "The shoe from the front")
    }

    @Test("A video's picture carries a play mark, a turntable's the 360° symbol, a model's the AR symbol; a photo none")
    func marks() {
        #expect(GalleryItem.Kind.photo.markSymbol == nil)
        #expect(Self.clip.kind.markSymbol == "play.fill")
        #expect(Self.turntable.kind.markSymbol == "rotate.3d")
        #expect(Self.model.kind.markSymbol == "arkit")
        // One 360° symbol: the turntable full screen shows the one its tile shows.
        #expect(TurntableLook.symbol == Self.turntable.kind.markSymbol)
        #expect(MediaThumbnailLook.markSymbol(kind: Self.turntable.kind, transfer: .complete) == "rotate.3d")
        #expect(MediaThumbnailLook.markSymbol(kind: Self.model.kind, transfer: .complete) == "arkit")
    }

    @Test("A page's tap writes a turntable's and a model's kind, never the app's words")
    func openedKinds() {
        let log = ComponentLog()
        let events = MediaThumbnailEvents(log: log.log)
        MediaThumbnailLook.open(kind: Self.turntable.kind, viewOnce: nil, events: events) {}
        MediaThumbnailLook.open(kind: Self.model.kind, viewOnce: nil, events: events) {}
        #expect(log.written == [
            LogCoverageTests.Written(.info, "opened kind=turntable"),
            LogCoverageTests.Written(.info, "opened kind=model")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("360") || $0.message.contains("room") })
    }

    @Test("Full screen, a turntable turns in place of a picture, and the pages hold still on it so a drag turns it")
    func fullScreenContent() {
        let frames = (0..<8).map { ImageReference(id: "spin-\($0)") }
        #expect(MediaViewerLook.content(of: Self.turntable, playsVideo: false)
            == .turntable(frames: frames, label: Self.turntableLabel))
        // A hidden turntable shows its lock, as a hidden photo does; a model shows its picture, as a video's frame.
        let hidden = GalleryItem(id: "h", image: nil, kind: Self.turntable.kind)
        #expect(MediaViewerLook.content(of: hidden, playsVideo: true) == .picture)
        #expect(MediaViewerLook.content(of: Self.model, playsVideo: true) == .picture)
        #expect(MediaViewerLook.content(of: Self.clip, playsVideo: true) == .video)
        #expect(MediaViewerLook.content(of: Self.clip, playsVideo: false) == .picture)
        #expect(MediaViewerLook.content(of: Self.front, playsVideo: true) == .picture)
        // The pages move under a picture, not under a zoomed one, nor under a turntable.
        #expect(MediaViewerLook.pagesMove(isZoomed: false, showing: .picture))
        #expect(!MediaViewerLook.pagesMove(isZoomed: true, showing: .picture))
        let turning = MediaViewerLook.Content.turntable(frames: frames, label: Self.turntableLabel)
        #expect(!MediaViewerLook.pagesMove(isZoomed: false, showing: turning))
        #expect(MediaViewerLook.pagesMove(isZoomed: false, showing: .video))
    }

    @Test("Drawn full screen, a turntable's page is the turntable, named by the app, its frames loading")
    func drawnTurntablePage() {
        let page = MediaViewerPage(
            item: MediaViewerItem(Self.turntable),
            playsVideo: false,
            video: { _ in EmptyView() },
            close: {},
            tap: {}
        )
        let values = AppliedAccessibilityReading.values(
            in: page.frame(width: 390, height: 600).imageLoader(FakeImageLoader(.cancelled))
        )
        #expect(values.contains {
            let words = AccessibilityWords($0)
            return words.label == "360-degree view" && words.value == "In progress"
        })
        let picture = LoadedImageReading(.loading, of: Self.turntable.image, hasLoader: true)
        #expect(!values.contains(ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: picture)))
    }

    @Test("Drawn, the strip reads its turntable and its model by the app's words")
    func drawnKinds() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductGallery(Self.kinds, selection: .constant(0)).frame(width: 320, height: 420)
        )
        #expect(applied.contains(
            ThumbnailStripLook.accessibility(Self.reading(Self.turntable), at: 1, of: 3, isSelected: false)
        ))
        #expect(applied.contains(
            ThumbnailStripLook.accessibility(Self.reading(Self.model), at: 2, of: 3, isSelected: false)
        ))
    }

    @Test(
        "With a turntable and a model, it draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func kindsDraw(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ProductGallery(Self.kinds, selection: .constant(1)),
            width: 300,
            height: 380,
            family: family,
            direction: direction
        )
    }
}
