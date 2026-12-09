import CoreImage
import Foundation
import ImageIO
import Testing
@testable import NamusKitMedia

@Suite("Placeholders")
struct PlaceholderTests {
    let processor = PhotoProcessor()

    @Test("A placeholder is a tiny JPEG within the byte limit, in the picture's shape")
    func makesTinyJPEG() async throws {
        let source = Fixtures.encoded(width: 1200, height: 600, properties: Fixtures.cameraMetadata)
        let placeholder = try await processor.placeholder(of: .data(source))
        #expect(placeholder.pixelSize == PixelSize(width: 1200, height: 600))
        #expect(placeholder.jpegData.count <= Placeholder.maximumByteCount)
        #expect(placeholder.jpegData.starts(with: [0xFF, 0xD8, 0xFF]))
        #expect(Fixtures.storedSize(of: placeholder.jpegData) == PixelSize(width: 32, height: 16))
        #expect(Fixtures.properties(of: placeholder.jpegData)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test("A placeholder of a photo on its side is upright")
    func upright() async throws {
        let source = Fixtures.encoded(width: 300, height: 100, properties: [kCGImagePropertyOrientation: 6])
        let placeholder = try await processor.placeholder(of: .data(source))
        #expect(placeholder.pixelSize == PixelSize(width: 100, height: 300))
        let tiny = Fixtures.storedSize(of: placeholder.jpegData)
        #expect(tiny.height > tiny.width)
    }

    @Test("A received placeholder is accepted when it's a small JPEG")
    func acceptsReceived() async throws {
        let made = try await processor.placeholder(of: .data(Fixtures.encoded(width: 64, height: 48)))
        let received = try Placeholder(jpegData: made.jpegData, pixelSize: PixelSize(width: 640, height: 480))
        #expect(received.pixelSize == PixelSize(width: 640, height: 480))
    }

    @Test("A received placeholder that isn't a JPEG is refused")
    func refusesNonJPEG() throws {
        let png = Fixtures.encoded(width: 16, height: 16, type: .png)
        #expect(throws: MediaError.malformedData) {
            try Placeholder(jpegData: png, pixelSize: PixelSize(width: 16, height: 16))
        }
        #expect(throws: MediaError.malformedData) {
            try Placeholder(jpegData: Data([0xFF, 0xD8, 0xFF, 0x00]), pixelSize: PixelSize(width: 16, height: 16))
        }
    }

    @Test("A received placeholder that claims a large picture is refused before it's decoded")
    func refusesLargeJPEG() throws {
        let large = try Fixtures.smallJPEG(width: 100, height: 4)
        #expect(large.count <= Placeholder.maximumByteCount, "the fixture must be small in bytes, large in pixels")
        #expect(throws: MediaError.malformedData) {
            try Placeholder(jpegData: large, pixelSize: PixelSize(width: 100, height: 4))
        }
    }

    @Test("A received placeholder past the byte limit is refused")
    func refusesTooManyBytes() throws {
        var bytes = Fixtures.encoded(width: 8, height: 8)
        bytes.append(Data(count: Placeholder.maximumByteCount))
        #expect(throws: MediaError.malformedData) {
            try Placeholder(jpegData: bytes, pixelSize: PixelSize(width: 8, height: 8))
        }
    }

    @Test("A JPEG's colour profile is removed, and the rest kept byte for byte")
    func removesColorProfile() throws {
        let profile: [UInt8] = [0xFF, 0xE2, 0x00, 0x10] + Array("ICC_PROFILE\0".utf8) + [0x01, 0x01]
        let comment: [UInt8] = [0xFF, 0xFE, 0x00, 0x04, 0x61, 0x62]
        let scan: [UInt8] = [0xFF, 0xDA, 0x00, 0x02, 0x11, 0x22, 0xFF, 0xD9]
        let jpeg = Data([0xFF, 0xD8] + profile + comment + scan)
        #expect(Placeholder.removingColorProfile(from: jpeg) == Data([0xFF, 0xD8] + comment + scan))

        let notJPEG = Data([0x89, 0x50, 0x4E, 0x47])
        #expect(Placeholder.removingColorProfile(from: notJPEG) == notJPEG)
        let cutShort = Data([0xFF, 0xD8, 0xFF, 0xE2, 0x00, 0x40, 0x00])
        #expect(Placeholder.removingColorProfile(from: cutShort) == cutShort)
    }

    @Test("A placeholder for an empty picture is refused")
    func refusesEmptySize() throws {
        let bytes = Fixtures.encoded(width: 8, height: 8)
        #expect(throws: MediaError.malformedData) {
            try Placeholder(jpegData: bytes, pixelSize: PixelSize(width: 0, height: 8))
        }
    }

    @Test("The blurred image is the placeholder scaled up eight times")
    func blurs() async throws {
        let placeholder = try await processor.placeholder(of: .data(Fixtures.encoded(width: 640, height: 320)))
        let blurred = try #require(placeholder.blurredImage(using: CIContext()))
        #expect(blurred.width == 32 * 8)
        #expect(blurred.height == 16 * 8)
    }
}
