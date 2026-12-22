import Foundation
import Testing
@testable import NamusKitMedia

@Suite("Media descriptors")
struct MediaDescriptorTests {
    let hash = ContentHash(of: Data("the media".utf8))

    /// One TLV record as the format writes it, for tags and lengths below 128: tag, length, value.
    func record(_ tag: UInt8, _ value: [UInt8]) -> [UInt8] {
        precondition(value.count < 128)
        return [tag, UInt8(value.count)] + value
    }

    /// The fields a descriptor must have: kind 1, a size of 5 bytes, and the hash.
    var requiredRecords: [UInt8] {
        record(1, [1]) + record(2, [5]) + record(3, Array(hash.rawRepresentation))
    }

    @Test("A descriptor with every field comes back from its bytes unchanged")
    func roundTripsEveryField() async throws {
        let placeholder = try await PhotoProcessor().placeholder(of: .data(Fixtures.encoded(width: 64, height: 48)))
        let descriptor = try MediaDescriptor(
            kind: .video,
            byteCount: 12_345_678,
            contentHash: hash,
            mimeType: "video/mp4",
            pixelSize: PixelSize(width: 1280, height: 720),
            duration: .milliseconds(61_250),
            keyReference: Data((0..<48).map { UInt8($0) }),
            placeholder: placeholder,
            waveform: Waveform(levels: [0, 0.25, 0.5, 1])
        )
        let decoded = try MediaDescriptor(rawRepresentation: descriptor.rawRepresentation)
        #expect(decoded == descriptor)
        #expect(decoded.placeholder?.pixelSize == PixelSize(width: 64, height: 48))
        #expect(decoded.waveform?.barCount == 4)
    }

    @Test("A descriptor with only the required fields comes back with the rest absent")
    func roundTripsRequiredFields() throws {
        let descriptor = try MediaDescriptor(kind: .voiceNote, byteCount: 0, contentHash: hash)
        let decoded = try MediaDescriptor(rawRepresentation: descriptor.rawRepresentation)
        #expect(decoded == descriptor)
        #expect(decoded.mimeType == nil)
        #expect(decoded.pixelSize == nil)
        #expect(decoded.duration == nil)
        #expect(decoded.keyReference == nil)
        #expect(decoded.placeholder == nil)
        #expect(decoded.waveform == nil)
    }

    @Test("The binary form is the version, then each field as a LEB128 tag, a LEB128 length and the value")
    func goldenBytes() throws {
        let descriptor = try MediaDescriptor(
            kind: .photo, byteCount: 300, contentHash: hash, pixelSize: PixelSize(width: 4, height: 3)
        )
        let expected: [UInt8] = [0x01]
            + record(1, [1])
            + record(2, [0xAC, 0x02])   // 300 as LEB128
            + record(3, Array(hash.rawRepresentation))
            + record(5, [4, 3])
        #expect(Array(descriptor.rawRepresentation) == expected)
    }

    @Test("A duration is kept to the nearest millisecond")
    func roundsDuration() throws {
        let descriptor = try MediaDescriptor(
            kind: .voiceNote, byteCount: 1, contentHash: hash, duration: .microseconds(1_234_567)
        )
        #expect(descriptor.duration == .milliseconds(1235))
        #expect(try MediaDescriptor(rawRepresentation: descriptor.rawRepresentation).duration == .milliseconds(1235))
    }

    @Test("A kind this kit doesn't define travels as its number")
    func keepsUnknownKind() throws {
        let document = MediaKind(rawValue: 200)
        let descriptor = try MediaDescriptor(kind: document, byteCount: 1, contentHash: hash)
        #expect(try MediaDescriptor(rawRepresentation: descriptor.rawRepresentation).kind == document)
        // The kind is a LEB128 varint like every other integer: 200 takes two bytes.
        let expected: [UInt8] = [0x01]
            + record(1, [0xC8, 0x01])
            + record(2, [1])
            + record(3, Array(hash.rawRepresentation))
        #expect(Array(descriptor.rawRepresentation) == expected)
        #expect(document.description == "kind 200")
        #expect(MediaKind.voiceNote.description == "voiceNote")
    }

    @Test("Fields a newer writer adds are skipped")
    func skipsUnknownFields() throws {
        let bytes = [0x01] + requiredRecords + record(99, [1, 2, 3]) + record(42, []) + record(99, [4])
        let decoded = try MediaDescriptor(rawRepresentation: bytes)
        #expect(decoded.kind == .photo)
        #expect(decoded.byteCount == 5)
        #expect(decoded.contentHash == hash)
    }

    @Test("A newer version of the format is reported, not misread")
    func reportsNewerVersion() {
        #expect(throws: MediaError.unsupportedVersion) {
            try MediaDescriptor(rawRepresentation: [0x02] + requiredRecords)
        }
    }

    @Test("Bytes missing a required field, cut short, or repeating a field are refused", arguments: [
        "no kind", "no size", "no hash", "truncated", "repeated", "empty", "short hash", "two-byte kind",
        "kind past a byte", "bad text", "extra pixel bytes", "zero width"
    ])
    func refusesMalformed(_ name: String) throws {
        let hashBytes = Array(hash.rawRepresentation)
        let cases: [String: [UInt8]] = [
            "no kind": [0x01] + record(2, [5]) + record(3, hashBytes),
            "no size": [0x01] + record(1, [1]) + record(3, hashBytes),
            "no hash": [0x01] + record(1, [1]) + record(2, [5]),
            "truncated": Array(([0x01] + requiredRecords).dropLast()),
            "repeated": [0x01] + requiredRecords + record(2, [6]),
            "empty": [],
            "short hash": [0x01] + record(1, [1]) + record(2, [5]) + record(3, Array(hashBytes.prefix(31))),
            "two-byte kind": [0x01] + record(1, [1, 2]) + record(2, [5]) + record(3, hashBytes),
            "kind past a byte": [0x01] + record(1, [0xAC, 0x02]) + record(2, [5]) + record(3, hashBytes),
            "bad text": [0x01] + requiredRecords + record(4, [0xFF, 0xFE]),
            "extra pixel bytes": [0x01] + requiredRecords + record(5, [4, 3, 0]),
            "zero width": [0x01] + requiredRecords + record(5, [0, 3])
        ]
        let bytes = try #require(cases[name])
        #expect(throws: MediaError.malformedData) {
            try MediaDescriptor(rawRepresentation: bytes)
        }
    }

    @Test("A placeholder in the bytes that isn't a small JPEG is refused")
    func refusesBadPlaceholder() {
        let bytes = [0x01] + requiredRecords + record(8, [4, 3, 0x89, 0x50, 0x4E, 0x47])
        #expect(throws: MediaError.malformedData) {
            try MediaDescriptor(rawRepresentation: bytes)
        }
    }

    @Test("Values outside the limits are refused when a descriptor is made")
    func refusesOutOfLimits() {
        let tooLongType = String(repeating: "a", count: MediaDescriptor.maximumMIMETypeLength + 1)
        let tooLongKey = Data(count: MediaDescriptor.maximumKeyReferenceLength + 1)
        let attempts: [() throws -> MediaDescriptor] = [
            { try MediaDescriptor(kind: .photo, byteCount: -1, contentHash: hash) },
            { try MediaDescriptor(kind: .photo, byteCount: 1, contentHash: hash, mimeType: tooLongType) },
            { try MediaDescriptor(kind: .photo, byteCount: 1, contentHash: hash, keyReference: tooLongKey) },
            {
                try MediaDescriptor(
                    kind: .photo, byteCount: 1, contentHash: hash, pixelSize: PixelSize(width: 0, height: 1)
                )
            },
            {
                try MediaDescriptor(
                    kind: .photo, byteCount: 1, contentHash: hash,
                    pixelSize: PixelSize(width: MediaDescriptor.maximumDimension + 1, height: 1)
                )
            },
            { try MediaDescriptor(kind: .video, byteCount: 1, contentHash: hash, duration: .seconds(-1)) },
            {
                try MediaDescriptor(
                    kind: .video, byteCount: 1, contentHash: hash,
                    duration: MediaDescriptor.maximumDuration + .seconds(1)
                )
            }
        ]
        for attempt in attempts {
            #expect(throws: MediaError.malformedData) { try attempt() }
        }
    }

    @Test("The limits themselves are allowed")
    func allowsLimits() throws {
        let descriptor = try MediaDescriptor(
            kind: .video,
            byteCount: .max,
            contentHash: hash,
            mimeType: String(repeating: "a", count: MediaDescriptor.maximumMIMETypeLength),
            pixelSize: PixelSize(width: MediaDescriptor.maximumDimension, height: 1),
            duration: MediaDescriptor.maximumDuration,
            keyReference: Data(count: MediaDescriptor.maximumKeyReferenceLength),
            waveform: Waveform(levels: Array(repeating: 0.5, count: Waveform.maximumBarCount))
        )
        #expect(try MediaDescriptor(rawRepresentation: descriptor.rawRepresentation) == descriptor)
    }
}

@Suite("Content hashes")
struct ContentHashTests {
    /// SHA-256 of "abc", from FIPS 180-2.
    let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    @Test("The hash of bytes is their SHA-256")
    func hashesBytes() {
        #expect(ContentHash(of: Data("abc".utf8)).hexEncodedString() == abc)
        #expect(ContentHash(of: Data("abc".utf8)).description == abc)
    }

    @Test("A file hashes to the same as its bytes, across blocks")
    func hashesFile() async throws {
        let directory = try TemporaryDirectory()
        let bytes = Data((0..<(FileReading.blockSize * 2 + 17)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let file = try directory.write(bytes, to: "file.bin")
        #expect(try await ContentHash(contentsOf: file) == ContentHash(of: bytes))
        let empty = try directory.write(Data(), to: "empty.bin")
        #expect(try await ContentHash(contentsOf: empty) == ContentHash(of: Data()))
    }

    @Test("A missing file can't be accessed")
    func missingFile() async throws {
        let directory = try TemporaryDirectory()
        await #expect(throws: MediaError.fileAccessFailed) {
            try await ContentHash(contentsOf: directory.file("missing"))
        }
    }

    @Test("Hex reads back in either letter case")
    func readsHex() throws {
        let hash = try ContentHash(hexEncoded: abc.uppercased())
        #expect(hash == ContentHash(of: Data("abc".utf8)))
        #expect(try ContentHash(rawRepresentation: hash.rawRepresentation) == hash)
    }

    @Test("Anything but 32 bytes or 64 hex digits is refused", arguments: [
        "", "ab", "zz" + String(repeating: "0", count: 62), String(repeating: "0", count: 66)
    ])
    func refusesBadHex(_ text: String) {
        #expect(throws: MediaError.malformedData) { try ContentHash(hexEncoded: text) }
    }

    @Test("Raw bytes of the wrong length are refused")
    func refusesBadLength() {
        #expect(throws: MediaError.malformedData) { try ContentHash(rawRepresentation: Data(count: 31)) }
        #expect(throws: MediaError.malformedData) { try ContentHash(rawRepresentation: Data(count: 33)) }
    }
}

@Suite("Media errors")
struct MediaErrorTests {
    @Test("An error writes its case and number, nothing else", arguments: [
        (MediaError.chunkMismatch(index: 3), "MediaError.chunkMismatch 3"),
        (.chunkOutOfRange(index: 9), "MediaError.chunkOutOfRange 9"),
        (.unsupportedVersion, "MediaError.unsupportedVersion"),
        (.cancelled, "MediaError.cancelled"),
        (.exceedsDecodingLimits, "MediaError.exceedsDecodingLimits")
    ])
    func describes(error: MediaError, expected: String) {
        #expect(error.logDescription == expected)
        #expect(error.description == expected)
    }
}
