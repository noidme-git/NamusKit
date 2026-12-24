import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A zoomed photo that doesn't fill its frame, such as a wide photo in a tall frame, moves only as far as the picture
/// reaches past the frame: never into the empty bars beside it.
@MainActor
struct ZoomableImageLetterboxTests {
    static let tallFrame = CGSize(width: 300, height: 400)
    /// A wide photo, three by two, fitting the tall frame: 300 by 200, with a bar above it and one below.
    static let wide = ZoomFrame(tallFrame, picture: CGSize(width: 300, height: 200))

    @Test("Magnified, a wide photo moves across as far as it reaches, and up and down once it's taller than its frame")
    func panning() {
        // Twice as big it's 600 by 400: it moves 150 either way across, and not at all up or down.
        let twice = ZoomGeometry(scale: 2, offset: .zero)
        #expect(twice.panned(by: CGSize(width: 40, height: -30), in: Self.wide).offset == CGSize(width: 40, height: 0))
        #expect(twice.panned(by: CGSize(width: 1_000, height: 1_000), in: Self.wide).offset
            == CGSize(width: 150, height: 0))
        // One and a half times, 450 by 300: still shorter than the frame, so it stays in the middle up and down.
        let half = ZoomGeometry(scale: 1.5, offset: .zero)
        #expect(half.panned(by: CGSize(width: 1_000, height: 1_000), in: Self.wide).offset
            == CGSize(width: 75, height: 0))
        // Three times, 900 by 600: 300 across, and up or down as far as it's taller than the frame, 100.
        let thrice = ZoomGeometry(scale: 3, offset: .zero)
        #expect(thrice.panned(by: CGSize(width: -1_000, height: -1_000), in: Self.wide).offset
            == CGSize(width: -300, height: -100))
    }

    @Test("A zoom around a point in a bar keeps the picture in the middle while it's shorter than its frame")
    func anchored() {
        let tapped = ZoomGeometry.fit.toggled(at: CGPoint(x: -50, y: 180), in: Self.wide, zoomedScale: 2)
        #expect(tapped == ZoomGeometry(scale: 2, offset: CGSize(width: 50, height: 0)))
        let pinched = ZoomGeometry.fit.magnified(by: 1.5, around: CGPoint(x: 120, y: 150), in: Self.wide, maximum: 4)
        #expect(pinched == ZoomGeometry(scale: 1.5, offset: CGSize(width: -60, height: 0)))
        let stepped = ZoomGeometry.fit.stepped(.increment, through: [1, 2, 4], in: Self.wide)
        #expect(stepped == ZoomGeometry(scale: 2, offset: .zero))
    }

    @Test("A tall photo in a wide frame keeps to its own edges the same way, across")
    func tall() {
        let frame = ZoomFrame(CGSize(width: 400, height: 300), picture: CGSize(width: 200, height: 300))
        let twice = ZoomGeometry(scale: 2, offset: .zero)
        #expect(twice.panned(by: CGSize(width: 1_000, height: 1_000), in: frame).offset
            == CGSize(width: 0, height: 150))
        #expect(twice.panned(by: CGSize(width: -1_000, height: -1_000), in: frame).offset
            == CGSize(width: 0, height: -150))
    }

    @Test("The picture fills its frame until it's drawn, and is never taken as larger than the frame")
    func frames() {
        let frame = Self.tallFrame
        #expect(ZoomFrame(frame, picture: nil).picture == frame)
        #expect(Self.wide.picture == CGSize(width: 300, height: 200))
        #expect(Self.wide.size == frame)
        // A picture drawn to fill, cropped, reaches past its frame: the frame is all that shows.
        #expect(ZoomFrame(frame, picture: CGSize(width: 600, height: 400)).picture == frame)
        // Not laid out yet, or a size that isn't one.
        #expect(ZoomFrame(frame, picture: .zero).picture == frame)
        #expect(ZoomFrame(frame, picture: CGSize(width: CGFloat.nan, height: 200)).picture == frame)
        #expect(ZoomFrame(frame, picture: CGSize(width: 300, height: CGFloat.infinity)).picture == frame)
        // Filling its frame, a magnified picture moves as far as the frame's size past its edges.
        #expect(ZoomGeometry(scale: 2, offset: .zero).panned(by: CGSize(width: 1_000, height: 1_000),
            in: ZoomFrame(frame, picture: nil)).offset == CGSize(width: 150, height: 200))
    }

    /// A zoomed photo kept to the edges of the frame it had, so turning the phone, or the picture showing at last,
    /// left a bar past the picture's edge until the next pan.
    @Test("As the frame or the picture changes, a magnified picture is kept to its edges there; a fitting one stays")
    func refitted() {
        // Twice as big, moved as far as a picture filling the tall frame reaches: then the wide picture is drawn.
        let zoomed = ZoomGeometry(scale: 2, offset: CGSize(width: 150, height: 200))
        #expect(zoomed.refitted(to: Self.wide) == ZoomGeometry(scale: 2, offset: CGSize(width: 150, height: 0)))
        // The phone turns: the frame is wide, 400 by 300, and a picture of its shape fills it; twice that reaches 200
        // across and 150 up and down.
        let turned = ZoomFrame(CGSize(width: 400, height: 300), picture: CGSize(width: 400, height: 300))
        let far = ZoomGeometry(scale: 2, offset: CGSize(width: -900, height: 900))
        #expect(far.refitted(to: turned) == ZoomGeometry(scale: 2, offset: CGSize(width: -200, height: 150)))
        // Fitting, or pulled down to close: as it is.
        #expect(ZoomGeometry.fit.refitted(to: Self.wide) == .fit)
        let pulled = ZoomGeometry.fit.pulled(by: CGSize(width: 0, height: 80))
        #expect(pulled.refitted(to: Self.wide) == pulled)
    }

    @Test("Once loaded, a picture asked to measure tells the views around it the size it draws at, fitting its frame")
    func reported() async throws {
        let reported = HeldValue<CGSize?>(nil)
        let drawn = DrawnAccessibility(
            LoadedImage(ImageReference(id: "wide-photo"), contentMode: .fit, failure: .retry, measuresPicture: true)
                .frame(width: 300, height: 400)
                .onPreferenceChange(LoadedPictureSizeKey.self) { reported.value = $0 }
                .imageLoader(WidePictureLoader())
        )
        #expect(reported.value == nil, "no picture shows while it loads")
        // The load runs in the image's task, which a yield lets finish; the next drawing shows the picture.
        for _ in 0..<20 where reported.value == nil {
            await Task.yield()
            drawn.redraw()
        }
        let size = try #require(reported.value, "the loaded picture tells its size")
        #expect(abs(size.width - 300) < 0.5)
        #expect(abs(size.height - 200) < 0.5)
    }

    /// Every loaded image measured its picture and told the views around it, though only a zoom reads it.
    @Test("An image no view asked to measure tells nothing of its picture's size, once loaded too")
    func plainImageTellsNothing() async throws {
        let reported = HeldValue<CGSize?>(nil)
        let stage = HeldValue<LoadedImageStage?>(nil)
        let drawn = DrawnAccessibility(
            LoadedImage(ImageReference(id: "wide-photo"), contentMode: .fit)
                .frame(width: 300, height: 400)
                .onPreferenceChange(LoadedPictureSizeKey.self) { reported.value = $0 }
                .onPreferenceChange(LoadedImageStageKey.self) { stage.value = $0 }
                .imageLoader(WidePictureLoader())
        )
        for _ in 0..<20 where stage.value != .loaded {
            await Task.yield()
            drawn.redraw()
        }
        #expect(stage.value == .loaded, "the picture shows")
        #expect(reported.value == nil)
    }

    @Test("A preference with two pictures below keeps the first drawn")
    func firstPicture() {
        var value: CGSize? = CGSize(width: 10, height: 20)
        LoadedPictureSizeKey.reduce(value: &value) { CGSize(width: 30, height: 40) }
        #expect(value == CGSize(width: 10, height: 20))
        var none: CGSize?
        LoadedPictureSizeKey.reduce(value: &none) { CGSize(width: 30, height: 40) }
        #expect(none == CGSize(width: 30, height: 40))
    }
}

/// A loader that hands back one picture three pixels wide for every two high, whatever it's asked for.
private final class WidePictureLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        guard let context = CGContext(
            data: nil,
            width: 30,
            height: 20,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw FakeLoadFailure.offline }
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 20))
        guard let picture = context.makeImage() else { throw FakeLoadFailure.offline }
        return Image(decorative: picture, scale: 1)
    }
}
