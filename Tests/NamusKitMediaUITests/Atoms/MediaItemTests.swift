import Foundation
import NamusKitMedia
import Testing
@testable import NamusKitMediaUI

@Suite("A media item")
struct MediaItemTests {
    @Test("An item made from a descriptor takes its kind, shape, length, size and placeholder")
    func fromDescriptor() throws {
        let placeholder = try makePlaceholder(for: PixelSize(width: 1920, height: 1080))
        let descriptor = try MediaDescriptor(
            kind: .video,
            byteCount: 4_200_000,
            contentHash: ContentHash(of: Data("zebra".utf8)),
            mimeType: "video/mp4",
            pixelSize: PixelSize(width: 1920, height: 1080),
            duration: .milliseconds(42_500),
            keyReference: Data([1, 2, 3]),
            placeholder: placeholder
        )

        let item = MediaItem(id: "zebra-1", descriptor: descriptor, date: at(60), allowsExport: false)

        #expect(item.id == "zebra-1")
        #expect(item.kind == .video)
        #expect(item.date == at(60))
        #expect(item.pixelSize == PixelSize(width: 1920, height: 1080))
        #expect(item.duration == .milliseconds(42_500))
        #expect(item.byteCount == 4_200_000)
        #expect(item.placeholder == placeholder)
        #expect(item.isOnDevice == false)
        #expect(item.allowsExport == false)
        #expect(item.isConcealed == false)
    }

    @Test("A new item is off the device, free to export and visible unless it says otherwise")
    func defaults() {
        let item = MediaItem(id: "zebra-1", kind: .photo, date: testStartDate)

        #expect(item.isOnDevice == false)
        #expect(item.allowsExport)
        #expect(item.isConcealed == false)
        #expect(item.pixelSize == nil)
        #expect(item.duration == nil)
        #expect(item.byteCount == nil)
        #expect(item.placeholder == nil)
    }

    @Test("Its shape comes from its size, or else its placeholder's")
    func aspectRatio() throws {
        let wide = makeItem("wide", pixelSize: PixelSize(width: 400, height: 200))
        #expect(wide.aspectRatio == 2)

        var fromPlaceholder = makeItem("tall")
        fromPlaceholder.placeholder = try makePlaceholder(for: PixelSize(width: 300, height: 600))
        #expect(fromPlaceholder.aspectRatio == 0.5)

        var emptySize = fromPlaceholder
        emptySize.pixelSize = PixelSize(width: 0, height: 100)
        #expect(emptySize.aspectRatio == 0.5)

        #expect(makeItem("unknown").aspectRatio == nil)
        #expect(makeItem("empty", pixelSize: PixelSize(width: 0, height: 0)).aspectRatio == nil)
    }
}
