import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ZoomableImageTests {
    static let photo = ImageReference(id: "photo-1", accessibilityLabel: Text(verbatim: "A beach"))
    static let frame = ZoomFrame(CGSize(width: 300, height: 400), picture: nil)

    @Test("A pinch magnifies within fitting and the most, around the fingers, and the picture never leaves its frame")
    func pinching() {
        let twice = ZoomGeometry.fit.magnified(by: 2, around: .zero, in: Self.frame, maximum: 4)
        #expect(twice == ZoomGeometry(scale: 2, offset: .zero))
        #expect(ZoomGeometry.fit.magnified(by: 10, around: .zero, in: Self.frame, maximum: 4).scale == 4)
        #expect(twice.magnified(by: 0.1, around: .zero, in: Self.frame, maximum: 4) == .fit)
        #expect(ZoomGeometry.fit.magnified(by: .nan, around: .zero, in: Self.frame, maximum: 4) == .fit)
        // The point under the fingers stays under them: 100 points right of the centre stays there at twice the size.
        let around = ZoomGeometry.fit.magnified(by: 2, around: CGPoint(x: 100, y: 0), in: Self.frame, maximum: 4)
        #expect(around.offset == CGSize(width: -100, height: 0))
        // At twice the size, the picture reaches 150 points past each side of a 300-point frame, and no further.
        let edge = ZoomGeometry.fit.magnified(by: 2, around: CGPoint(x: 200, y: 0), in: Self.frame, maximum: 4)
        #expect(edge.offset.width == -150)
    }

    @Test("A drag pans a magnified picture within its frame; fitting, it pulls down only")
    func panning() {
        let twice = ZoomGeometry(scale: 2, offset: .zero)
        #expect(twice.panned(by: CGSize(width: 40, height: -30), in: Self.frame).offset
            == CGSize(width: 40, height: -30))
        #expect(twice.panned(by: CGSize(width: 1_000, height: 1_000), in: Self.frame).offset
            == CGSize(width: 150, height: 200))
        #expect(ZoomGeometry.fit.pulled(by: CGSize(width: 50, height: 80)).offset == CGSize(width: 0, height: 80))
        #expect(ZoomGeometry.fit.pulled(by: CGSize(width: 0, height: -80)).offset == .zero)
    }

    @Test("A double tap zooms to twice the size around the tap, and back to fitting from any zoom")
    func doubleTap() {
        let zoomed = ZoomGeometry.fit.toggled(at: CGPoint(x: -50, y: 20), in: Self.frame, zoomedScale: 2)
        #expect(zoomed == ZoomGeometry(scale: 2, offset: CGSize(width: 50, height: -20)))
        #expect(zoomed.toggled(at: .zero, in: Self.frame, zoomedScale: 2) == .fit)
        #expect(ZoomGeometry(scale: 3.5, offset: .zero).toggled(at: .zero, in: Self.frame, zoomedScale: 2) == .fit)
    }

    @Test("VoiceOver's swipes step through fitting, twice and the most, around the centre, and stop at each end")
    func stepping() {
        let levels = ZoomableImageLook.levels(maximum: 4)
        #expect(levels == [1, 2, 4])
        #expect(ZoomableImageLook.levels(maximum: 1.5) == [1, 1.5])
        let twice = ZoomGeometry.fit.stepped(.increment, through: levels, in: Self.frame)
        #expect(twice == ZoomGeometry(scale: 2, offset: .zero))
        #expect(twice?.stepped(.increment, through: levels, in: Self.frame)?.scale == 4)
        #expect(ZoomGeometry(scale: 4, offset: .zero).stepped(.increment, through: levels, in: Self.frame) == nil)
        #expect(ZoomGeometry(scale: 3, offset: .zero).stepped(.decrement, through: levels, in: Self.frame)?.scale == 2)
        #expect(ZoomGeometry.fit.stepped(.decrement, through: levels, in: Self.frame) == nil)
    }

    @Test("The log reads a zoom as a band, never the scale", arguments: [
        (1.0, ZoomBand.fit), (1.004, .fit), (1.5, .upToTwice), (2, .upToTwice), (3, .upToFourTimes),
        (4, .upToFourTimes), (6, .beyondFourTimes)
    ])
    func bands(scale: CGFloat, band: ZoomBand) {
        #expect(ZoomBand(scale: scale) == band)
    }

    @Test("A pull down closes it past a fifth of its height, or flicked past two fifths; a short one settles back")
    func dismissing() {
        #expect(ZoomableImageLook.dismisses(distance: 90, predicted: 90, height: 400))
        #expect(ZoomableImageLook.dismisses(distance: 30, predicted: 200, height: 400))
        #expect(!ZoomableImageLook.dismisses(distance: 30, predicted: 60, height: 400))
        #expect(!ZoomableImageLook.dismisses(distance: 30, predicted: 60, height: 0))
    }

    /// The pull had no axis: a swipe to the next page that arced down moved the picture down with the page, and a
    /// flick whose downward part was fast enough closed the viewer instead of paging.
    @Test("Only a drag that starts more down than sideways pulls the picture; a page swipe that arcs down never does")
    func pullAxis() {
        #expect(ZoomableImageLook.pulls(firstMove: CGSize(width: 2, height: 12)))
        #expect(ZoomableImageLook.pulls(firstMove: CGSize(width: -6, height: 9)))
        #expect(!ZoomableImageLook.pulls(firstMove: CGSize(width: 12, height: 4)), "a swipe to the next page")
        #expect(!ZoomableImageLook.pulls(firstMove: CGSize(width: -12, height: 11)), "to the page before")
        #expect(!ZoomableImageLook.pulls(firstMove: CGSize(width: 10, height: 10)), "as far each way: the pages'")
    }

    @Test("VoiceOver reads the picture with its zoom, adjustable, and Escape closes it only where the app can close it")
    func words() throws {
        let picture = LoadedImageReading(.loaded, of: Self.photo, hasLoader: true)
        let fit = ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: picture)
        #expect(AccessibilityWords(fit).label == "A beach")
        #expect(AccessibilityWords(fit).value == "100%")
        #expect(fit.traits.contains(.isImage))
        #expect(fit.adjustment != nil)
        #expect(fit.element == .ignoringParts)
        #expect(fit.escape?.value(as: ZoomableImageLook.Action.self) == .dismiss)
        let zoomed = ZoomableImageLook.accessibility(
            zoom: ZoomGeometry(scale: 2, offset: .zero),
            canDismiss: false,
            picture: picture
        )
        #expect(AccessibilityWords(zoomed).value == "200%")
        #expect(zoomed.escape == nil)
        let image = ZoomableImage(Self.photo) {}.frame(width: 300, height: 400)
        let applied = AppliedAccessibilityReading.values(in: image)
        let drawn = LoadedImageReading(.loading, of: Self.photo, hasLoader: false)
        #expect(applied.contains(ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: drawn)))
    }

    @Test("A picture the app gave no words is still named, Photo, with why it doesn't show yet and Try Again")
    func unlabelled() throws {
        let image = ZoomableImage(ImageReference(id: "photo-2")) {}.frame(width: 300, height: 400)
        let element = try #require(AppliedAccessibilityReading.values(in: image).first(where: { $0.adjustment != nil }))
        #expect(AccessibilityWords(element).label == "Photo", "never only its zoom")
        #expect(element.traits.contains(.isImage))
        func words(_ stage: LoadedImageStage, of reference: ImageReference?) -> AccessibilityWords {
            let picture = LoadedImageReading(stage, of: reference, hasLoader: true)
            return AccessibilityWords(ZoomableImageLook.accessibility(zoom: .fit, canDismiss: false, picture: picture))
        }
        let unlabelled = ImageReference(id: "photo-2")
        #expect(words(.loading, of: unlabelled).label == "Photo, Loading")
        #expect(words(.failed, of: unlabelled).label == "Photo, Couldn't load")
        #expect(words(.failed, of: unlabelled).actionNames == ["Try Again"])
        #expect(words(.loaded, of: unlabelled).actionNames.isEmpty)
        #expect(words(.loading, of: nil).label == "Photo, Hidden", "never what a hidden picture shows")
        #expect(words(.failed, of: Self.photo).label == "A beach, Couldn't load")
    }

    @Test("Its picture is drawn to its frame's edges without overriding the theme, so the theme's log stays quiet")
    func edgeToEdge() {
        let log = ComponentLog()
        _ = Stage(ZoomableImage(Self.photo) {}.frame(width: 300, height: 400).log(log.log))
        #expect(log.written.contains(LogCoverageTests.Written(.notice, "shown")))
        #expect(!log.sink.entries.contains { $0.category == ThemeEvents.category })
    }

    @Test("Under a keyboard, plus or equals zooms in a step, minus out, and Escape closes it only where it can close")
    func keys() {
        #expect(ZoomableImageLook.keys == ["+", "=", "-", .escape])
        #expect(ZoomableImageLook.action(for: "+", canDismiss: false) == .zoom(.increment))
        #expect(ZoomableImageLook.action(for: "=", canDismiss: false) == .zoom(.increment))
        #expect(ZoomableImageLook.action(for: "-", canDismiss: false) == .zoom(.decrement))
        #expect(ZoomableImageLook.action(for: .escape, canDismiss: true) == .dismiss)
        #expect(ZoomableImageLook.action(for: .escape, canDismiss: false) == nil, "left to the views around it")
        #expect(ZoomableImageLook.action(for: "a", canDismiss: true) == nil)
    }

    @Test("It takes drags only where they move it or pull it closed, and tells the views around it while it's zoomed")
    func drags() async throws {
        #expect(!ZoomableImageLook.takesDrags(isZoomed: false, canDismiss: false), "a viewer's pages take them")
        #expect(ZoomableImageLook.takesDrags(isZoomed: false, canDismiss: true))
        #expect(ZoomableImageLook.takesDrags(isZoomed: true, canDismiss: false))
        let heard = HeldValue<[Bool]>([])
        let drawn = DrawnAccessibility(
            ZoomableImage(Self.photo)
                .frame(width: 300, height: 400)
                .onPreferenceChange(ZoomedKey.self) { heard.value.append($0) }
        )
        // The views around it hear a change once the drawing after it settles, as a screen's next update does.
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

    @Test("It writes that it showed, a zoom a person made by its band, and Escape closing it, never the picture")
    func logs() throws {
        let log = ComponentLog()
        var dismissed = 0
        let drawn = DrawnAccessibility(
            ZoomableImage(Self.photo) { dismissed += 1 }
                .frame(width: 300, height: 400)
                .log(log.log)
        )
        try drawn.adjust(.increment)
        try drawn.escape()
        #expect(dismissed == 1)
        let own = log.sink.entries.filter { $0.category == ZoomableImageEvents.category }
        #expect(own.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "shown"),
            LogCoverageTests.Written(.info, "zoomed band=upToTwice source=accessibility"),
            LogCoverageTests.Written(.notice, "dismissed source=accessibility")
        ])
    }

    @Test("A pinch writes where it settled at debug, and its band at info only where the band changed")
    func pinchLogs() {
        let log = ComponentLog()
        let events = ZoomableImageEvents(log: log.log)
        events.ended(.pinch, from: .fit, at: ZoomGeometry(scale: 3, offset: .zero))
        events.ended(.pinch, from: .upToFourTimes, at: ZoomGeometry(scale: 3.5, offset: .zero))
        events.ended(.doubleTap, from: .upToFourTimes, at: .fit)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "scale band=upToFourTimes"),
            LogCoverageTests.Written(.info, "zoomed band=upToFourTimes source=pinch"),
            LogCoverageTests.Written(.debug, "scale band=upToFourTimes"),
            LogCoverageTests.Written(.info, "zoomed band=fit source=doubleTap")
        ])
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ZoomableImage(Self.photo),
            width: 300,
            height: 400,
            family: family,
            direction: direction
        )
    }

    @Test("Its most magnification comes from its tokens: four times by default, and never below fitting")
    func tokens() {
        #expect(ZoomableImageTokens().resolvedMaximumScale == 4)
        #expect(ZoomableImageTokens(maximumScale: 6).resolvedMaximumScale == 6)
        #expect(ZoomableImageTokens(maximumScale: 0.5).resolvedMaximumScale == 1)
        #expect(ZoomableImageTokens(maximumScale: .nan).resolvedMaximumScale == 4)
        #expect(ZoomableImageTokens().overridden(by: ZoomableImageTokens(maximumScale: 3))
            == ZoomableImageTokens(maximumScale: 3))
        let components = Theme.Components(zoomableImage: ZoomableImageTokens(maximumScale: 3))
        #expect(components.overriddenNames == ["zoomableImage"])
    }
}
