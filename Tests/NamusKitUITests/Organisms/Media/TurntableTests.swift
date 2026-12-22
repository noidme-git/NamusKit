import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The counts of frames loaded a turntable reported as its frames came, first first.
@MainActor
final class TurntableProgress {
    /// The counts reported.
    private(set) var seen: [Int] = []

    /// Notes that `count` frames are loaded.
    func note(_ count: Int) {
        seen.append(count)
    }
}

@MainActor
struct TurntableTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = TurntableLook

    /// The app's frames, one photo every few degrees round the item.
    static let frames = (1...3).map { ImageReference(id: "shoe-frame-\($0)") }

    /// The app's name for the view.
    static let label = Text(verbatim: "360-degree view of the shoe")

    /// The frames, asked for at a size.
    static let request = TurntableRequest(frames: frames, pixelSize: CGSize(width: 300, height: 300))

    @Test("A drag across the whole width turns it once round; under half a frame's width it stays; it wraps both ways")
    func drag() {
        let width: CGFloat = 360
        let count = 36
        #expect(Look.frame(from: 0, translation: -10, width: width, count: count) == 1, "one frame's width to the left")
        #expect(Look.frame(from: 0, translation: 10, width: width, count: count) == 35, "back past the first")
        #expect(Look.frame(from: 5, translation: -360, width: width, count: count) == 5, "once round")
        #expect(Look.frame(from: 5, translation: -4, width: width, count: count) == 5, "under half a frame")
        #expect(Look.frame(from: 2, translation: -90, width: 0, count: count) == 2, "nothing laid out yet")
    }

    @Test("Its angle is its frame's share of a whole turn, in whole degrees, as the locale writes degrees")
    func angle() {
        #expect(Look.degrees(of: 9, count: 36) == 90)
        #expect(Look.degrees(of: 0, count: 36) == 0)
        #expect(Look.degrees(of: 1, count: 7) == 51)
        #expect(Look.angleWords(degrees: 90, locale: Locale(identifier: "en_US")) == "90°")
    }

    @Test("A swipe turns it an eighth of the way round, at least one frame, wrapping both ways")
    func step() {
        #expect(Look.step(count: 36) == 4)
        #expect(Look.step(count: 4) == 1)
        #expect(Look.stepped(0, by: .decrement, count: 36) == 32)
        #expect(Look.stepped(34, by: .increment, count: 36) == 2)
    }

    @Test("Of more than 36 frames it turns through 36, spread evenly round from the first; of 36 or fewer, every one")
    func turning() {
        let frames = (0..<100).map { ImageReference(id: "shoe-frame-\($0)") }
        #expect(Look.turning(Array(frames.prefix(36))) == Array(frames.prefix(36)))
        #expect(Look.turning(Array(frames.prefix(72))) == stride(from: 0, to: 72, by: 2).map { frames[$0] })
        let places = Look.turning(frames).compactMap { frames.firstIndex(of: $0) }
        #expect(places.count == 36 && places.first == 0)
        #expect(Set(zip(places.dropFirst(), places).map { $0 - $1 }) == [2, 3], "each 2 or 3 of the 100 after the last")
        #expect(Look.turning([]).isEmpty)
    }

    @Test("The frame count is written as a band, never the count")
    func band() {
        let bands = [1, 12, 13, 36, 72, 73].map { Look.band(of: $0) }
        #expect(bands == [.upToTwelve, .upToTwelve, .upToThirtySix, .upToThirtySix, .upToSeventyTwo, .overSeventyTwo])
    }

    @Test("VoiceOver reads the app's name, then In progress while the frames load, then the angle, adjustable")
    func accessibility() {
        let loading = Look.accessibility(label: Self.label, load: .loading(loaded: 1), angle: "0°")
        #expect(AccessibilityWords(loading).label == "360-degree view of the shoe")
        #expect(AccessibilityWords(loading).value == "In progress")
        #expect(loading.adjustment == nil, "nothing to turn yet")
        let ready = Look.accessibility(label: Self.label, load: .ready([Image(systemName: "photo")]), angle: "90°")
        #expect(AccessibilityWords(ready).value == "90°")
        #expect(ready.adjustment != nil)
        let failed = Look.accessibility(label: Self.label, load: .failed, angle: "0°")
        #expect(failed.adjustment == nil && AccessibilityWords(failed).value == nil)
    }

    @Test("Every frame loads through the image's loading, in order, its progress told as each comes")
    func loads() async {
        let log = ComponentLog()
        let progress = TurntableProgress()
        let loaded = await Look.loadFrames(
            Self.request,
            loader: FakeImageLoader(.image),
            clock: ViewClock(ManualClock()),
            events: TurntableEvents(log: log.log)
        ) { progress.note($0) }
        guard case .ready(let images) = loaded else {
            Issue.record("not ready: \(String(describing: loaded))")
            return
        }
        #expect(images.count == 3)
        #expect(progress.seen == [1, 2, 3])
        let own = log.sink.entries.filter { $0.category == TurntableEvents.category }.map(Written.init)
        #expect(own == [Written(.debug, "loaded frames=upToTwelve")])
        let imageEntries = log.sink.entries.filter { $0.category == LoadedImageEvents.category }
        #expect(imageEntries.count == 6, "each frame loading, then loaded")
    }

    @Test("A frame that fails stops the load, which shows the first frame alone; cancelled, it's still loading")
    func failed() async {
        let loader = FakeImageLoader(.failure)
        let log = ComponentLog()
        let failed = await Look.loadFrames(
            Self.request,
            loader: loader,
            clock: ViewClock(ManualClock()),
            events: TurntableEvents(log: log.log)
        ) { _ in }
        #expect(failed == .failed)
        #expect(loader.pixelSizes.count == 1, "no more asked for")
        let cancelled = await Look.loadFrames(
            Self.request,
            loader: FakeImageLoader(.cancelled),
            clock: ViewClock(ManualClock()),
            events: TurntableEvents(log: log.log)
        ) { _ in }
        #expect(cancelled == nil)
    }

    @Test("A drag that turned it is written once, as it ends; one that didn't, and a swipe, alike")
    func turned() {
        let log = ComponentLog()
        let events = TurntableEvents(log: log.log)
        Look.ended(from: 0, at: 3, events: events)
        Look.ended(from: 3, at: 3, events: events)
        #expect(Look.adjusted(0, by: .increment, count: 36, events: events) == 4)
        #expect(log.written == [Written(.info, "turned"), Written(.info, "turned")])
    }

    @Test("Drawn, before its frames load, it's one element named by the app, In progress")
    func drawn() {
        // A load that's cancelled leaves the frames loading, as the turntable shows them until they come.
        let values = AppliedAccessibilityReading.values(
            in: Turntable(frames: Self.frames, label: Self.label)
                .frame(width: 320, height: 320)
                .imageLoader(FakeImageLoader(.cancelled))
        )
        #expect(values.contains {
            let words = AccessibilityWords($0)
            return words.label == "360-degree view of the shoe" && words.value == "In progress"
        })
    }

    /// Only the pure step was checked: a swipe that set no frame, or turned the wrong way, still passed every test. And
    /// drawn, the frames never stayed loaded: the turntable turned adjustable as they came, which rebuilt the view its
    /// load's task was on, and the new task loaded them all again, so nothing could turn.
    @Test("Drawn, once its frames load, a swipe up turns it an eighth of the way round, written once")
    func swipes() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Turntable(frames: (1...8).map { ImageReference(id: "shoe-frame-\($0)") }, label: Self.label)
                .frame(width: 320, height: 320)
                .imageLoader(FakeImageLoader(.image))
                .environment(\.locale, Locale(identifier: "en_US"))
                .log(log.log)
        )
        let angle = { drawn.applied.first { $0.adjustment != nil }.flatMap { AccessibilityWords($0).value } }
        for _ in 0..<200 where angle() != "0°" {
            await Task.yield()
            drawn.redraw()
        }
        #expect(angle() == "0°", "its frames loaded once, the first showing")
        try drawn.adjust(.increment)
        // The angle shows once the drawing after the swipe settles, as a screen's next update does.
        for _ in 0..<20 where angle() != "45°" {
            await Task.yield()
            drawn.redraw()
        }
        #expect(angle() == "45°", "a step on of the eight frames")
        let own = log.sink.entries.filter { $0.category == TurntableEvents.category }.map(Written.init)
        #expect(own.filter { $0.message == "turned" } == [Written(.info, "turned")])
    }

    /// The symbol was the palette's mark colour straight on the app's photo, promised to read on the theme's surfaces
    /// only, so a dark or busy photo could hide it; and it stayed after a failure, where nothing turns.
    @Test("The 360° symbol stands on the surface over media while it loads and once it turns; never after a failure")
    func symbol() {
        #expect(Look.symbolSurface == .overlayOnMedia, "as every mark over a picture")
        #expect(Look.showsSymbol(in: .loading(loaded: 0)))
        #expect(Look.showsSymbol(in: .ready([Image(systemName: "photo")])))
        #expect(!Look.showsSymbol(in: .failed))
    }

    #if os(macOS)
    @Test("After a failure it draws the first frame alone, as a loaded image draws it, with no symbol over it")
    func failedDrawsNoSymbol() throws {
        // No loader: the turntable fails as it appears, and its first frame shows as a loaded image with none does.
        let failed = try ComponentDirection.drawSettled(
            Turntable(frames: Self.frames, label: Self.label).frame(width: 200, height: 200),
            in: .solid,
            direction: .leftToRight
        )
        let firstFrame = try ComponentDirection.drawSettled(
            LoadedImage(Self.frames.first, contentMode: .fit, failure: .placeholder).frame(width: 200, height: 200),
            in: .solid,
            direction: .leftToRight
        )
        try #require(failed.width == firstFrame.width && failed.height == firstFrame.height)
        let differing = (0..<failed.height).reduce(0) { total, row in
            total + (0..<failed.width).count { column in
                let one = failed.colour(column: column, row: row)
                let other = firstFrame.colour(column: column, row: row)
                return one.colour != other.colour || one.alpha != other.alpha
            }
        }
        #expect(differing == 0, "\(differing) pixels differ from the first frame alone")
    }
    #endif

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Turntable(frames: Self.frames, label: Self.label).frame(height: 320).padding(20),
            width: 400,
            height: 400,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Turntable(frames: Self.frames, label: Self.label).frame(height: 280),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
