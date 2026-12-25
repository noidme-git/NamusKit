import NamusKitUITesting
import Synchronization
import SwiftUI
import Testing
@testable import NamusKitUI

/// A turntable given more frames than it keeps decoded: it turns through 36 of them, spread evenly round the item from
/// the first, and says so in the log.
extension TurntableTests {
    /// Only the docs asked for 36 frames or fewer: given 72, it loaded and kept all 72 decoded, twice the memory the
    /// docs counted on, and nothing said so.
    @Test("Given 72 frames, it loads every second one, a swipe turns it 40°, and it writes that it was given too many")
    func tooManyFrames() async throws {
        let frames = (0..<72).map { ImageReference(id: "shoe-frame-\($0)") }
        let loader = FrameRecorder()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Turntable(frames: frames, label: Self.label)
                .frame(width: 320, height: 320)
                .imageLoader(loader)
                .environment(\.locale, Locale(identifier: "en_US"))
                .log(log.log)
        )
        // Its frames load one after another, each through the loader and back: a wait for each to be asked for, then
        // for the turntable to show the first once the last has come.
        for count in 1...(frames.count / 2) {
            await settle(drawn) { loader.asked.count >= count }
        }
        await settle(drawn) { Self.angle(in: drawn) == "0°" }
        try #require(Self.angle(in: drawn) == "0°", "its frames loaded")
        #expect(Set(loader.asked) == Set(stride(from: 0, to: 72, by: 2).map { frames[$0] }), "every second frame")
        try drawn.adjust(.increment)
        await settle(drawn) { Self.angle(in: drawn) == "40°" }
        #expect(Self.angle(in: drawn) == "40°", "an eighth of its 36 frames, 10° apart, is 4 of them")
        let own = log.sink.entries.filter { $0.category == TurntableEvents.category }.map(Written.init)
        #expect(own == [
            Written(.warning, "tooManyFrames frames=upToSeventyTwo"),
            Written(.debug, "loaded frames=upToThirtySix"),
            Written(.info, "turned")
        ])
    }
}

/// A loader that hands back a photo for each frame and notes the frames it was asked for.
private final class FrameRecorder: ImageLoader {
    private let frames = Mutex<[ImageReference]>([])

    /// The frames asked for, first first.
    var asked: [ImageReference] {
        frames.withLock { $0 }
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        frames.withLock { $0.append(reference) }
        return Image(systemName: "photo")
    }
}
