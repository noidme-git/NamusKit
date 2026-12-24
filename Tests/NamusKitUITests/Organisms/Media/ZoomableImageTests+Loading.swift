import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The picture was drawn at its frame's size and magnified: a loader that follows its contract decodes no more than the
/// frame's pixels, so a zoomed photo never showed more detail than it did fitting.
extension ZoomableImageTests {
    @Test("It asks the loader for the pixels it draws: its frame's while it fits, twice as many each way at twice")
    func asksForWhatItDraws() async throws {
        let loader = FakeImageLoader(.image)
        let size = CGSize(width: 300, height: 400)
        let drawn = DrawnAccessibility(
            ZoomableImage(Self.photo)
                .frame(width: size.width, height: size.height)
                .environment(\.displayScale, 2)
                .imageLoader(loader)
        )
        for _ in 0..<20 where loader.pixelSizes.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes == [CGSize(width: 600, height: 800)], "fitting: the frame's pixels")
        try drawn.adjust(.increment)
        for _ in 0..<20 where loader.pixelSizes.count < 2 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.last == CGSize(width: 1_200, height: 1_600), "at twice: twice as many each way")
    }

    /// The picture's reading hears its load only through the stage the picture reports: without it, VoiceOver read a
    /// photo that had loaded as "Loading" for good, and one that failed never offered Try Again.
    @Test("A picture that fails to load reads Couldn't load and offers Try Again, which asks the loader again")
    func failedPicture() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        let drawn = DrawnAccessibility(
            ZoomableImage(Self.photo).frame(width: 300, height: 400).imageLoader(loader).log(log.log)
        )
        let failed = ZoomableImageLook.accessibility(
            zoom: .fit,
            canDismiss: false,
            picture: LoadedImageReading(.failed, of: Self.photo, hasLoader: true)
        )
        // The load runs in the picture's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the picture reads its failed load")
        #expect(AccessibilityWords(failed).label == "A beach, Couldn't load")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the picture again")
        #expect(log.written.filter { $0.level == .info } == [Written(.info, "retryTapped")])
    }

    @Test("A zoom asks for the top of the band it settled in, never past the most it zooms, nor under its frame")
    func drawScales() {
        #expect(ZoomableImageLook.drawScale(in: .fit, maximum: 4) == 1)
        #expect(ZoomableImageLook.drawScale(in: .upToTwice, maximum: 4) == 2)
        #expect(ZoomableImageLook.drawScale(in: .upToFourTimes, maximum: 4) == 4)
        #expect(ZoomableImageLook.drawScale(in: .upToFourTimes, maximum: 3) == 3, "a theme that zooms less")
        #expect(ZoomableImageLook.drawScale(in: .beyondFourTimes, maximum: 6) == 6)
        #expect(ZoomableImageLook.drawScale(in: .upToTwice, maximum: 0.5) == 1, "never under its frame")
        #expect(LoadedImageRequest.drawn(0.5) == 1)
        #expect(LoadedImageRequest.drawn(.nan) == 1)
        #expect(LoadedImageRequest.drawn(3) == 3)
    }
}
