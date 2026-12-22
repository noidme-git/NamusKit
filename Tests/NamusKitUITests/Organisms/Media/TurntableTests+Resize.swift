import SwiftUI
import Testing
@testable import NamusKitUI

/// A turntable whose size changes once its frames turn, as the viewer's bars come and go or the screen rotates: its
/// load is keyed on the frames, so the frames in hand keep turning.
extension TurntableTests {
    /// The frames at a size.
    private static func request(_ side: CGFloat, frames: [ImageReference] = frames) -> TurntableRequest {
        TurntableRequest(frames: frames, pixelSize: CGSize(width: side, height: side))
    }

    @Test("A size its frames cover loads nothing; a larger one, a wider one or other frames load")
    func wanted() {
        let small = Self.request(200)
        let large = Self.request(320)
        #expect(TurntableLook.wanted(small, settled: nil) == small, "nothing loaded yet")
        #expect(TurntableLook.wanted(small, settled: large) == large, "smaller: the frames in hand, so nothing loads")
        #expect(TurntableLook.wanted(large, settled: large) == large)
        #expect(TurntableLook.wanted(large, settled: small) == large, "larger: sharper frames")
        let wide = TurntableRequest(frames: Self.frames, pixelSize: CGSize(width: 400, height: 100))
        #expect(TurntableLook.wanted(wide, settled: large) == wide, "wider than loaded, as after a rotation")
        let other = Self.request(200, frames: Array(Self.frames.reversed()))
        #expect(TurntableLook.wanted(other, settled: large) == other, "other frames")
    }

    @Test("Frames turning keep turning while the same frames load at a new size, and stay where that load fails")
    func resizeKeepsFrames() {
        let shown = TurntableLoad.ready([Image(systemName: "photo")])
        let sharper = TurntableLoad.ready([Image(systemName: "photo.fill")])
        let small = Self.request(200)
        let large = Self.request(320)
        #expect(TurntableLook.starting(shown, for: large, after: small) == shown)
        #expect(TurntableLook.starting(shown, for: Self.request(200, frames: []), after: small) == .loading(loaded: 0))
        #expect(TurntableLook.starting(.failed, for: large, after: small) == .loading(loaded: 0), "nothing to keep")
        #expect(TurntableLook.starting(.loading(loaded: 2), for: large, after: nil) == .loading(loaded: 0))
        #expect(TurntableLook.finished(sharper, showing: shown) == sharper)
        #expect(TurntableLook.finished(.failed, showing: shown) == shown, "the frames in hand stay")
        #expect(TurntableLook.finished(.failed, showing: .loading(loaded: 1)) == .failed)
    }

    /// The load was keyed on the size too, so each change of it, such as the viewer's bars hiding or showing, put
    /// the turntable back to its loading ring and decoded every frame again.
    @Test("Drawn smaller once its frames turn, it turns on where it was, with nothing loaded again")
    func drawnSmaller() async throws {
        let loader = FakeImageLoader(.image)
        let stand = TurntableStand(side: 320, loader: loader)
        let drawn = DrawnAccessibility(StandView(stand: stand))
        try await Self.turnAStep(drawn)
        let asked = loader.pixelSizes.count
        stand.side = 200
        // The settle window: as many turns as a load takes to ask for its first frame, and more.
        await PageChecks.settle(drawn) { false }
        #expect(loader.pixelSizes.count == asked, "nothing loaded again")
        #expect(Self.angle(in: drawn) == "45°", "still turning, where it was")
    }

    @Test("Drawn larger, it turns on while sharper frames load; where they fail, the frames in hand stay")
    func drawnLarger() async throws {
        let stand = TurntableStand(side: 200, loader: FakeImageLoader(.image))
        let drawn = DrawnAccessibility(StandView(stand: stand))
        try await Self.turnAStep(drawn)
        let failing = FakeImageLoader(.failure)
        stand.loader = failing
        stand.side = 320
        await PageChecks.settle(drawn) { !failing.pixelSizes.isEmpty }
        await PageChecks.settle(drawn) { false }
        #expect(!failing.pixelSizes.isEmpty, "the larger size asked for sharper frames")
        #expect(Self.angle(in: drawn) == "45°", "never back to loading, nor to the first frame alone")
    }

    /// Draws `drawn` until its eight frames turn, at most 200 times as they load one after another, then turns it a
    /// step, to 45°, as a swipe up does.
    private static func turnAStep(_ drawn: DrawnAccessibility) async throws {
        for _ in 0..<200 where angle(in: drawn) != "0°" {
            await Task.yield()
            drawn.redraw()
        }
        try drawn.adjust(.increment)
        await PageChecks.settle(drawn) { angle(in: drawn) == "45°" }
        try #require(angle(in: drawn) == "45°")
    }

    /// The angle VoiceOver reads of the turntable drawn in `drawn`, once its frames turn; nil before.
    private static func angle(in drawn: DrawnAccessibility) -> String? {
        drawn.applied.first { $0.adjustment != nil }.flatMap { AccessibilityWords($0).value }
    }
}

/// Where an app puts a turntable: a square it resizes, and the loader its frames load through.
@MainActor
@Observable
private final class TurntableStand {
    /// The square's side, in points.
    var side: CGFloat
    /// The loader the frames load through.
    var loader: FakeImageLoader

    /// A stand `side` points square, loading through `loader`.
    init(side: CGFloat, loader: FakeImageLoader) {
        self.side = side
        self.loader = loader
    }
}

/// Eight frames of a turntable on its stand, read in English.
private struct StandView: View {
    let stand: TurntableStand

    var body: some View {
        Turntable(frames: (1...8).map { ImageReference(id: "shoe-frame-\($0)") }, label: TurntableTests.label)
            .frame(width: stand.side, height: stand.side)
            .imageLoader(stand.loader)
            .environment(\.locale, Locale(identifier: "en_US"))
    }
}
