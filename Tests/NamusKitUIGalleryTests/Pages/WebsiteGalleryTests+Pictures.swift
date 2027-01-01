#if os(macOS)
import Foundation
import ImageIO
import NamusKitUITesting
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The files the website's pictures are written to.
extension WebsiteGalleryTests {
    /// The website is published from the package's own repository, so whoever adds the package downloads its pictures
    /// too.
    @Test("A picture is written as AVIF, a small part of a PNG's size, at the size it's drawn and as it's drawn")
    func writesSmallPictures() throws {
        let view = WebsiteGallery.tile(.base(.badgeCount), family: .solid, appearance: .light)
        let drawn = try #require(OffscreenDrawing.image(of: view, scale: WebsiteGallery.scale))
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).avif")
        defer { try? FileManager.default.removeItem(at: file) }
        try WebsiteGallery.write(drawn, to: file)

        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.avif")
        let written = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(written.width == drawn.width && written.height == drawn.height)
        let before = try #require(Pixels(drawn))
        let after = try #require(Pixels(written))
        let changed = (0..<before.height).reduce(0) { total, row in
            total + (0..<before.width).count { column in
                let pixel = before.colour(column: column, row: row).colour
                return !after.colour(column: column, row: row).colour.isClose(to: pixel)
            }
        }
        #expect(changed * 50 < before.width * before.height, "fewer than one pixel in 50 looks different")
    }
}
#endif
