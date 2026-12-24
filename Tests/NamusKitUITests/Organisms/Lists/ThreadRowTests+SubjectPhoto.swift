import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A subject's photo inside the row's one button: a failed load shows its placeholder, and the row offers Try Again
/// among its actions, as every control with a photo in it does; the avatar's own photo never decides it.
///
/// Each test waits only for a bounded number of yields, as the other rows' photo tests do, so it needs no time limit
/// of its own: one of a minute was spent waiting for the main actor alone in a full run of the kit's tests.
extension ThreadRowTests {
    @Test("A subject photo that fails shows its placeholder, and the row offers Try Again, which loads it again")
    func subjectTryAgain() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        var opened = 0
        let thread = Self.about(.init(Text(verbatim: "Road bike"), image: Self.bike))
        let row = ThreadRow(thread, actions: [.markRead]) { opened += 1 } perform: { _ in }
        let drawn = DrawnAccessibility(row.frame(width: 360).imageLoader(loader).log(log.log))
        let failed = ThreadRowLook.accessibility(
            title: thread.title,
            actions: [.markRead],
            photo: LoadedImageReading(.failed, of: Self.bike, hasLoader: true)
        )
        // The load runs in the photo's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the row reads the photo that failed")
        #expect(AccessibilityWords(failed).actionNames == ["Mark as Read", "Try Again"])
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the photo again")
        #expect(log.written.filter { $0.level == .info } == [Written(.info, "retryTapped")])
        #expect(opened == 0)
    }

    @Test("Only the subject photo's own load decides Try Again, never the avatar's photo on its corner")
    func avatarFailsAlone() async throws {
        let face = ImageReference(id: "face-1")
        var thread = Self.about(.init(Text(verbatim: "Road bike"), image: Self.bike))
        thread.image = face
        let drawn = DrawnAccessibility(Self.row(thread).imageLoader(FailsOnly(face.id)))
        let loaded = ThreadRowLook.accessibility(
            title: thread.title,
            actions: ThreadRowLook.placement(Self.every, for: thread).menu,
            photo: LoadedImageReading(.loaded, of: Self.bike, hasLoader: true)
        )
        for _ in 0..<20 where !drawn.applied.contains(loaded) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(loaded), "the subject's photo loaded")
        for _ in 0..<2 {
            await Task.yield()
            drawn.redraw()
        }
        let offersTryAgain = drawn.applied.contains { AccessibilityWords($0).actionNames.contains("Try Again") }
        #expect(!offersTryAgain, "the picture that failed is the avatar's, not the subject's")
    }
}

/// A loader that fails to load one picture and loads every other.
private final class FailsOnly: ImageLoader {
    /// The identifier of the picture it fails to load.
    let failing: String

    init(_ failing: String) {
        self.failing = failing
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        guard reference.id != failing else { throw FakeLoadFailure.offline }
        return Image(systemName: "photo")
    }
}
