import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import NamusKitMedia

@Suite("Photo processor")
struct PhotoProcessorTests {
    let processor = PhotoProcessor()

    @Test("A large photo is downscaled to the maximum dimension, keeping its shape")
    func downscalesToMaximumDimension() async throws {
        let source = Fixtures.encoded(width: 1200, height: 900)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(maximumDimension: 600))
        #expect(photo.image.pixelSize == PixelSize(width: 600, height: 450))
        #expect(Fixtures.storedSize(of: photo.image.data) == PixelSize(width: 600, height: 450))
        #expect(photo.image.format == .jpeg)
        #expect(photo.image.data.starts(with: [0xFF, 0xD8, 0xFF]))
    }

    @Test("A photo smaller than the maximum keeps its size: nothing is upscaled")
    func neverUpscales() async throws {
        let source = Fixtures.encoded(width: 300, height: 200)
        let photo = try await processor.prepare(.data(source))
        #expect(photo.image.pixelSize == PixelSize(width: 300, height: 200))
    }

    @Test("A file source prepares the same as its bytes")
    func preparesFromFile() async throws {
        let directory = try TemporaryDirectory()
        let source = Fixtures.encoded(width: 640, height: 480)
        let file = try directory.write(source, to: "photo.jpg")
        let fromFile = try await processor.prepare(.file(file), settings: PhotoSettings(maximumDimension: 320))
        let fromData = try await processor.prepare(.data(source), settings: PhotoSettings(maximumDimension: 320))
        #expect(fromFile.image.pixelSize == fromData.image.pixelSize)
        #expect(fromFile.image.data == fromData.image.data)
    }

    @Test("By default every piece of metadata is removed: place, camera, time and caption")
    func removesAllMetadataByDefault() async throws {
        let source = Fixtures.encoded(width: 400, height: 300, properties: Fixtures.cameraMetadata)
        #expect(Fixtures.properties(of: source)[kCGImagePropertyGPSDictionary] != nil, "the fixture must carry a place")

        let photo = try await processor.prepare(.data(source))
        let properties = Fixtures.properties(of: photo.image.data)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyIPTCDictionary] == nil)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFMake] == nil)
        #expect(tiff?[kCGImagePropertyTIFFModel] == nil)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(exif?[kCGImagePropertyExifLensModel] == nil)
    }

    @Test("Removing the location keeps the camera but drops the GPS position and place names")
    func removesOnlyLocation() async throws {
        let source = Fixtures.encoded(width: 400, height: 300, properties: Fixtures.cameraMetadata)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(metadata: .removeLocation))
        let properties = Fixtures.properties(of: photo.image.data)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFMake] as? String == "ExampleCamera")
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
        #expect(iptc?[kCGImagePropertyIPTCCity] == nil)
        #expect(iptc?[kCGImagePropertyIPTCContentLocationName] == nil)
        #expect(iptc?[kCGImagePropertyIPTCContentLocationCode] == nil)
        #expect(iptc?[kCGImagePropertyIPTCCaptionAbstract] as? String == "A caption")
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifOffsetTimeOriginal] == nil)
        #expect(exif?[kCGImagePropertyExifLensModel] as? String == "Example Lens")
    }

    @Test("Removing the location drops every IPTC field that can name a place, and every time-zone offset")
    func removesEveryPlaceField() {
        let place: [CFString: Any] = [kCGImagePropertyIPTCExtLocationLocationName: "Example Square"]
        let properties: [CFString: Any] = [
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCCity: "Example City",
                kCGImagePropertyIPTCSubLocation: "Example Street",
                kCGImagePropertyIPTCProvinceState: "Example State",
                kCGImagePropertyIPTCCountryPrimaryLocationName: "Example Country",
                kCGImagePropertyIPTCCountryPrimaryLocationCode: "EXC",
                kCGImagePropertyIPTCContentLocationName: "Example Park",
                kCGImagePropertyIPTCContentLocationCode: "EXP",
                kCGImagePropertyIPTCCreatorContactInfo: [kCGImagePropertyIPTCContactInfoCity: "Example City"],
                kCGImagePropertyIPTCExtLocationCreated: [place],
                kCGImagePropertyIPTCExtLocationShown: [place],
                kCGImagePropertyIPTCCaptionAbstract: "A caption",
                kCGImagePropertyIPTCByline: "A photographer"
            ] as [CFString: Any],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifOffsetTime: "+05:30",
                kCGImagePropertyExifOffsetTimeOriginal: "+05:30",
                kCGImagePropertyExifOffsetTimeDigitized: "+05:30",
                kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05"
            ] as [CFString: Any],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.97] as [CFString: Any]
        ]
        let kept = ImageWriter.metadata(from: properties, keeping: .removeLocation)
        #expect(kept[kCGImagePropertyGPSDictionary] == nil)
        let iptc = kept[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
        #expect(Set((iptc ?? [:]).keys.map { $0 as String }) == [
            kCGImagePropertyIPTCCaptionAbstract as String, kCGImagePropertyIPTCByline as String
        ])
        let exif = kept[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(Set((exif ?? [:]).keys.map { $0 as String }) == [kCGImagePropertyExifDateTimeOriginal as String])
    }

    @Test("Keeping all metadata keeps the place too")
    func keepsAllMetadata() async throws {
        let source = Fixtures.encoded(width: 400, height: 300, properties: Fixtures.cameraMetadata)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(metadata: .keepAll))
        let properties = Fixtures.properties(of: photo.image.data)
        let gps = try #require(properties[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        #expect(gps[kCGImagePropertyGPSLatitude] != nil)
    }

    @Test("A photo stored on its side comes out upright, with its sides swapped and no rotation left to apply",
          arguments: [MetadataPolicy.removeAll, .keepAll])
    func turnsUpright(policy: MetadataPolicy) async throws {
        // Orientation 6: stored 200 wide and 100 high, shown turned a quarter clockwise.
        let source = Fixtures.encoded(width: 200, height: 100, properties: [kCGImagePropertyOrientation: 6])
        #expect(try processor.pixelSize(of: .data(source)) == PixelSize(width: 100, height: 200))

        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(metadata: policy))
        #expect(photo.image.pixelSize == PixelSize(width: 100, height: 200))
        #expect(Fixtures.storedSize(of: photo.image.data) == PixelSize(width: 100, height: 200))
        let properties = Fixtures.properties(of: photo.image.data)
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
        #expect(orientation == nil || orientation == 1)
    }

    @Test("HEIC encoding writes an HEIF file")
    func encodesHEIC() async throws {
        let source = Fixtures.encoded(width: 400, height: 300)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(encoding: .heic()))
        #expect(photo.image.format == .heic)
        // An HEIF file starts with a box whose type is "ftyp".
        #expect(photo.image.data.dropFirst(4).prefix(4) == Data("ftyp".utf8))
        let type = CGImageSourceGetType(CGImageSourceCreateWithData(photo.image.data as CFData, nil)!) as String?
        #expect(type == UTType.heic.identifier)
    }

    @Test("A byte limit steps the quality down, then shrinks the photo, until it fits")
    func fitsByteLimit() async throws {
        let source = Fixtures.encoded(width: 1000, height: 1000)
        let unlimited = try await processor.prepare(.data(source), settings: PhotoSettings(maximumDimension: 1000))
        let limit = 30_000
        #expect(unlimited.image.data.count > limit, "the fixture must start over the limit")

        let photo = try await processor.prepare(
            .data(source),
            settings: PhotoSettings(maximumDimension: 1000, maximumByteCount: limit)
        )
        #expect(photo.image.data.count <= limit)
        #expect(photo.image.pixelSize.width == photo.image.pixelSize.height, "the shape is kept")
    }

    @Test("A byte limit no photo can meet throws instead of returning a larger file")
    func impossibleByteLimitThrows() async throws {
        let source = Fixtures.encoded(width: 400, height: 400)
        await #expect(throws: MediaError.exceedsByteLimit) {
            try await processor.prepare(.data(source), settings: PhotoSettings(maximumByteCount: 100))
        }
    }

    @Test("A thumbnail and a placeholder are made beside the photo by default")
    func makesThumbnailAndPlaceholder() async throws {
        let source = Fixtures.encoded(width: 1200, height: 900)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(maximumDimension: 600))
        let thumbnail = try #require(photo.thumbnail)
        #expect(thumbnail.pixelSize == PixelSize(width: 320, height: 240))
        #expect(thumbnail.format == .jpeg)
        let placeholder = try #require(photo.placeholder)
        #expect(placeholder.pixelSize == photo.image.pixelSize)
    }

    @Test("A thumbnail is never larger than the photo it's made beside")
    func thumbnailNoLargerThanPhoto() async throws {
        let source = Fixtures.encoded(width: 1200, height: 900)
        let photo = try await processor.prepare(
            .data(source),
            settings: PhotoSettings(maximumDimension: 200, thumbnailDimension: 320)
        )
        #expect(try #require(photo.thumbnail).pixelSize == PixelSize(width: 200, height: 150))
    }

    @Test("Settings without a thumbnail or placeholder make neither")
    func skipsThumbnailAndPlaceholder() async throws {
        let source = Fixtures.encoded(width: 300, height: 200)
        let photo = try await processor.prepare(
            .data(source),
            settings: PhotoSettings(thumbnailDimension: nil, includesPlaceholder: false)
        )
        #expect(photo.thumbnail == nil)
        #expect(photo.placeholder == nil)
    }

    @Test("A thumbnail of a received photo is upright, small and without metadata")
    func thumbnailOfReceivedPhoto() async throws {
        let source = Fixtures.encoded(
            width: 800, height: 400,
            properties: Fixtures.cameraMetadata.merging([kCGImagePropertyOrientation: 8]) { first, _ in first }
        )
        let thumbnail = try await processor.thumbnail(of: .data(source), maximumDimension: 100)
        #expect(thumbnail.pixelSize == PixelSize(width: 50, height: 100))
        #expect(Fixtures.properties(of: thumbnail.data)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test("A PNG is read as well as a JPEG")
    func readsPNG() async throws {
        let source = Fixtures.encoded(width: 120, height: 80, type: .png)
        let photo = try await processor.prepare(.data(source))
        #expect(photo.image.pixelSize == PixelSize(width: 120, height: 80))
        #expect(photo.image.format == .jpeg)
    }

    @Test("Bytes that aren't an image are unreadable")
    func rejectsNonImage() async throws {
        await #expect(throws: MediaError.unreadable) {
            try await processor.prepare(.data(Data("not a picture".utf8)))
        }
        #expect(throws: MediaError.unreadable) {
            try processor.pixelSize(of: .data(Data()))
        }
    }

    @Test("A file that isn't there is unreadable")
    func rejectsMissingFile() async throws {
        let directory = try TemporaryDirectory()
        await #expect(throws: MediaError.unreadable) {
            try await processor.prepare(.file(directory.file("missing.jpg")))
        }
    }

    @Test("An image past the decoding limits is refused before it's decoded")
    func refusesImagePastLimits() async throws {
        let strict = PhotoProcessor(limits: DecodingLimits(maximumDimension: 150, maximumPixelCount: 100_000))
        let source = Fixtures.encoded(width: 200, height: 100)
        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await strict.prepare(.data(source))
        }
        #expect(throws: MediaError.exceedsDecodingLimits) {
            try strict.pixelSize(of: .data(source))
        }
        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await strict.placeholder(of: .data(source))
        }
    }

    @Test("Preparing in a cancelled task throws cancelled")
    func honoursCancellation() async throws {
        let source = Fixtures.encoded(width: 400, height: 300)
        let processor = processor
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await processor.prepare(.data(source))
        }
        await #expect(throws: MediaError.cancelled) {
            try await task.value
        }
    }
}

@Suite("Pixel sizes and decoding limits")
struct PixelSizeTests {
    @Test("Fitting keeps the shape and rounds to whole pixels", arguments: [
        (PixelSize(width: 4000, height: 3000), 2048, PixelSize(width: 2048, height: 1536)),
        (PixelSize(width: 3000, height: 4000), 1000, PixelSize(width: 750, height: 1000)),
        (PixelSize(width: 100, height: 50), 2048, PixelSize(width: 100, height: 50)),
        (PixelSize(width: 10_000, height: 1), 100, PixelSize(width: 100, height: 1)),
        (PixelSize(width: 333, height: 333), 100, PixelSize(width: 100, height: 100))
    ])
    func fitting(size: PixelSize, maximum: Int, expected: PixelSize) {
        #expect(size.fitting(within: maximum) == expected)
    }

    @Test("An empty size is left as it is, and its aspect ratio is 1")
    func emptySize() {
        let empty = PixelSize(width: 0, height: 10)
        #expect(empty.isEmpty)
        #expect(empty.fitting(within: 5) == empty)
        #expect(empty.aspectRatio == 1)
        #expect(PixelSize(width: 20, height: 10).aspectRatio == 2)
    }

    @Test("The standard limits allow a phone's photo and refuse a bomb")
    func standardLimits() {
        let limits = DecodingLimits.standard
        #expect(limits.allows(PixelSize(width: 4032, height: 3024)))
        #expect(limits.allows(PixelSize(width: 8192, height: 4096)))
        #expect(!limits.allows(PixelSize(width: 8193, height: 10)))
        #expect(!limits.allows(PixelSize(width: 8192, height: 8192)), "64 million pixels is past the count")
        #expect(!limits.allows(PixelSize(width: 0, height: 10)))
        #expect(!limits.allows(PixelSize(width: -5, height: 10)))
    }

    @Test("A pixel count that overflows is refused, not wrapped")
    func overflowingCount() {
        let limits = DecodingLimits(maximumDimension: .max, maximumPixelCount: .max)
        #expect(!limits.allows(PixelSize(width: .max, height: 2)))
    }

    @Test("A size describes itself as width by height")
    func description() {
        #expect(PixelSize(width: 1920, height: 1080).description == "1920×1080")
    }
}
