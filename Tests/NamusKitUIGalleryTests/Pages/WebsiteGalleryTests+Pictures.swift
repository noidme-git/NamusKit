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
    /// too. A whole page is measured: a PNG of a small component is small itself, so it says little of what AVIF saves.
    @Test("A page's picture is written as AVIF, at most a sixth of a PNG's size, as it's drawn")
    func writesSmallPictures() throws {
        let view = WebsiteGallery.tile(.page(.conversation), family: .solid, appearance: .light)
        let drawn = try #require(OffscreenDrawing.image(of: view, scale: WebsiteGallery.scale))
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).avif")
        defer { try? FileManager.default.removeItem(at: file) }
        try WebsiteGallery.write(drawn, to: file)

        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.avif")
        let written = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        try #require(written.width == drawn.width && written.height == drawn.height)
        let size = try Data(contentsOf: file).count
        let pngSize = try pngSize(of: drawn)
        #expect(size * 6 <= pngSize, "\(size) bytes as AVIF, \(pngSize) as PNG")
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

    /// How many bytes `image` takes as PNG.
    private func pngSize(of image: CGImage) throws -> Int {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data.length
    }
}
#endif
