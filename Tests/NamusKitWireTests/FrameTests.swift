import Foundation
import Testing
@testable import NamusKitWire

struct FrameTests {
    private static let prefixes: [IntegerEncoding] = [.uint8, .uint16, .uint32(.littleEndian), .uint64, .leb128]

    @Test func encodesTheLengthThenThePayload() throws {
        let format = FrameFormat(lengthPrefix: .uint16, maximumPayloadLength: 100)
        #expect(try format.encode(Data([0xAA, 0xBB])) == Data([0x00, 0x02, 0xAA, 0xBB]))
        #expect(try format.encode(Data()) == Data([0x00, 0x00]))
    }

    @Test func refusesToEncodeAPayloadOverTheMaximum() {
        let format = FrameFormat(lengthPrefix: .uint32, maximumPayloadLength: 3)
        #expect(throws: WireError.lengthExceedsMaximum(length: 4, maximum: 3)) { try format.encode(Data(count: 4)) }
        let narrow = FrameFormat(lengthPrefix: .uint8, maximumPayloadLength: 1_000)
        #expect(throws: WireError.lengthExceedsMaximum(length: 256, maximum: 255)) {
            try narrow.encode(Data(count: 256))
        }
    }

    /// The property the decoder exists for: however the stream is cut, the same frames come out, in order.
    @Test(arguments: prefixes)
    func decodesGeneratedStreamsCutAnywhere(prefix: IntegerEncoding) throws {
        let format = FrameFormat(lengthPrefix: prefix, maximumPayloadLength: 255)
        var generator = SeededGenerator(seed: 0xF4A3E)
        for index in 0..<200 {
            let payloads = (0..<Int.random(in: 0...8, using: &generator)).map { _ in generator.bytes(upTo: 255) }
            var stream = Data()
            for payload in payloads { stream += try format.encode(payload) }
            var decoder = FrameDecoder(format: format)
            var decoded: [Data] = []
            for chunk in generator.chunks(of: stream, maximumChunkLength: Int.random(in: 1...40, using: &generator)) {
                decoded += try decoder.decode(chunk)
                #expect(decoder.bufferedByteCount <= 255 + 10, "case \(index)")
            }
            #expect(decoded == payloads, "case \(index)")
            #expect(decoder.bufferedByteCount == 0, "case \(index)")
            #expect(throws: Never.self, "case \(index)") { try decoder.finish() }
        }
    }

    @Test func decodesOneByteAtATime() throws {
        let format = FrameFormat(lengthPrefix: .uint32, maximumPayloadLength: 1_000)
        let payloads = [Data("first".utf8), Data(), Data(repeating: 7, count: 300)]
        var stream = Data()
        for payload in payloads { stream += try format.encode(payload) }
        var decoder = FrameDecoder(format: format)
        var decoded: [Data] = []
        for byte in stream { decoded += try decoder.decode(CollectionOfOne(byte)) }
        #expect(decoded == payloads)
    }

    @Test func decodesManyFramesFromOneChunk() throws {
        let format = FrameFormat(lengthPrefix: .uint8, maximumPayloadLength: 10)
        var decoder = FrameDecoder(format: format)
        let frames = try decoder.decode(Data([0x01, 0xAA, 0x00, 0x02, 0xBB, 0xCC, 0x03, 0xDD]))
        #expect(frames == [Data([0xAA]), Data(), Data([0xBB, 0xCC])])
        #expect(decoder.bufferedByteCount == 2)
    }

    /// A frame over the maximum is refused from its length alone, before any of its payload is held.
    @Test func refusesAnOversizedFrameFromItsLength() {
        let format = FrameFormat(lengthPrefix: .uint32, maximumPayloadLength: 1_024)
        var decoder = FrameDecoder(format: format)
        #expect(throws: WireError.lengthExceedsMaximum(length: 0x7FFF_FFFF, maximum: 1_024)) {
            try decoder.decode(Data([0x7F, 0xFF, 0xFF, 0xFF]))
        }
        #expect(decoder.bufferedByteCount == 0)
    }

    @Test func acceptsAFrameOfExactlyTheMaximum() throws {
        let format = FrameFormat(lengthPrefix: .uint16, maximumPayloadLength: 4)
        var decoder = FrameDecoder(format: format)
        #expect(try decoder.decode(Data([0x00, 0x04, 1, 2, 3, 4])) == [Data([1, 2, 3, 4])])
        #expect(throws: WireError.lengthExceedsMaximum(length: 5, maximum: 4)) {
            try decoder.decode(Data([0x00, 0x05]))
        }
    }

    /// Once framing is lost nothing after it can be trusted, so the decoder keeps refusing.
    @Test func keepsRefusingAfterAnError() {
        var decoder = FrameDecoder(format: FrameFormat(lengthPrefix: .uint8, maximumPayloadLength: 1))
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.decode(Data([0x02])) }
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.decode(Data([0x00])) }
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.finish() }
    }

    @Test func refusesANonCanonicalVarintLength() {
        var decoder = FrameDecoder(format: FrameFormat(lengthPrefix: .leb128, maximumPayloadLength: 100))
        #expect(throws: WireError.nonCanonical) { try decoder.decode(Data([0x81, 0x00, 0xAA])) }
    }

    @Test func refusesAVarintLengthThatNeverEnds() {
        var decoder = FrameDecoder(format: FrameFormat(lengthPrefix: .leb128, maximumPayloadLength: 100))
        #expect(throws: WireError.valueOutOfRange) { try decoder.decode(Data(repeating: 0x80, count: 10)) }
    }

    @Test func waitsForAVarintLengthSplitAcrossChunks() throws {
        var decoder = FrameDecoder(format: FrameFormat(lengthPrefix: .leb128, maximumPayloadLength: 200))
        #expect(try decoder.decode(Data([0x80])).isEmpty)
        #expect(try decoder.decode(Data([0x01])).isEmpty)
        #expect(try decoder.decode(Data(repeating: 9, count: 128)) == [Data(repeating: 9, count: 128)])
    }

    @Test func finishingInsideAFrameIsTruncation() throws {
        let format = FrameFormat(lengthPrefix: .uint16, maximumPayloadLength: 100)
        let stream = try format.encode(Data("hello".utf8))
        for cut in 1..<stream.count {
            var decoder = FrameDecoder(format: format)
            #expect(try decoder.decode(stream.prefix(cut)).isEmpty, "cut \(cut)")
            #expect(throws: WireError.truncated, "cut \(cut)") { try decoder.finish() }
        }
    }
}
