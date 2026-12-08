import Foundation
import Testing
@testable import NamusKitWire

struct FrameTests {
    private static let prefixes: [IntegerEncoding] = [.uint8, .uint16, .uint32(.little), .uint64, .leb128]

    @Test func encodesTheLengthThenThePayload() throws {
        let format = FrameFormat(maximumPayloadLength: 100, lengthPrefix: .uint16)
        #expect(try format.encode(Data([0xAA, 0xBB])) == Data([0x00, 0x02, 0xAA, 0xBB]))
        #expect(try format.encode(Data()) == Data([0x00, 0x00]))
    }

    @Test func writesAFourByteBigEndianLengthUnlessToldOtherwise() throws {
        let format = FrameFormat(maximumPayloadLength: 100)
        #expect(format.lengthPrefix == .uint32)
        #expect(try format.encode(Data([0xAA])) == Data([0x00, 0x00, 0x00, 0x01, 0xAA]))
    }

    @Test func refusesToEncodeAPayloadOverTheMaximum() {
        let format = FrameFormat(maximumPayloadLength: 3, lengthPrefix: .uint32)
        #expect(throws: WireError.lengthExceedsMaximum(length: 4, maximum: 3)) { try format.encode(Data(count: 4)) }
        let narrow = FrameFormat(maximumPayloadLength: 1_000, lengthPrefix: .uint8)
        #expect(throws: WireError.lengthExceedsMaximum(length: 256, maximum: 255)) {
            try narrow.encode(Data(count: 256))
        }
    }

    /// The property the decoder exists for: however the stream is cut, the same frames come out, in order.
    @Test(arguments: prefixes)
    func decodesGeneratedStreamsCutAnywhere(prefix: IntegerEncoding) throws {
        let format = FrameFormat(maximumPayloadLength: 255, lengthPrefix: prefix)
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
        let format = FrameFormat(maximumPayloadLength: 1_000, lengthPrefix: .uint32)
        let payloads = [Data("first".utf8), Data(), Data(repeating: 7, count: 300)]
        var stream = Data()
        for payload in payloads { stream += try format.encode(payload) }
        var decoder = FrameDecoder(format: format)
        var decoded: [Data] = []
        for byte in stream { decoded += try decoder.decode(CollectionOfOne(byte)) }
        #expect(decoded == payloads)
    }

    @Test func decodesManyFramesFromOneChunk() throws {
        let format = FrameFormat(maximumPayloadLength: 10, lengthPrefix: .uint8)
        var decoder = FrameDecoder(format: format)
        let frames = try decoder.decode(Data([0x01, 0xAA, 0x00, 0x02, 0xBB, 0xCC, 0x03, 0xDD]))
        #expect(frames == [Data([0xAA]), Data(), Data([0xBB, 0xCC])])
        #expect(decoder.bufferedByteCount == 2)
    }

    /// A frame over the maximum is refused from its length alone, before any of its payload is held.
    @Test func refusesAnOversizedFrameFromItsLength() {
        let format = FrameFormat(maximumPayloadLength: 1_024, lengthPrefix: .uint32)
        var decoder = FrameDecoder(format: format)
        #expect(throws: WireError.lengthExceedsMaximum(length: 0x7FFF_FFFF, maximum: 1_024)) {
            try decoder.decode(Data([0x7F, 0xFF, 0xFF, 0xFF]))
        }
        #expect(decoder.bufferedByteCount == 0)
    }

    @Test func acceptsAFrameOfExactlyTheMaximum() throws {
        let format = FrameFormat(maximumPayloadLength: 4, lengthPrefix: .uint16)
        var decoder = FrameDecoder(format: format)
        #expect(try decoder.decode(Data([0x00, 0x04, 1, 2, 3, 4])) == [Data([1, 2, 3, 4])])
        #expect(throws: WireError.lengthExceedsMaximum(length: 5, maximum: 4)) {
            try decoder.decode(Data([0x00, 0x05]))
        }
    }

    /// Once framing is lost nothing after it can be trusted, so the decoder keeps refusing.
    @Test func keepsRefusingAfterAnError() {
        var decoder = FrameDecoder(format: FrameFormat(maximumPayloadLength: 1, lengthPrefix: .uint8))
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.decode(Data([0x02])) }
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.decode(Data([0x00])) }
        #expect(throws: WireError.lengthExceedsMaximum(length: 2, maximum: 1)) { try decoder.finish() }
    }

    /// A bad length never takes the whole frames before it: they come out whether or not the same chunk carries the
    /// bad length, and the error follows on the next call.
    @Test func keepsTheFramesBeforeABadLength() throws {
        let format = FrameFormat(maximumPayloadLength: 4, lengthPrefix: .uint8)
        let refusal = WireError.lengthExceedsMaximum(length: 9, maximum: 4)

        var together = FrameDecoder(format: format)
        #expect(try together.decode(Data([0x01, 0xAA, 0x09])) == [Data([0xAA])])
        #expect(together.bufferedByteCount == 0)
        #expect(throws: refusal) { try together.decode(Data([0x00])) }
        #expect(throws: refusal) { try together.finish() }

        var split = FrameDecoder(format: format)
        #expect(try split.decode(Data([0x01, 0xAA])) == [Data([0xAA])])
        #expect(throws: refusal) { try split.decode(Data([0x09])) }
        #expect(throws: refusal) { try split.finish() }
    }

    /// However a stream that ends in a bad length is cut, the same frames come out before the same error.
    @Test func decodesTheSameFramesBeforeABadLengthHoweverTheStreamIsCut() throws {
        let format = FrameFormat(maximumPayloadLength: 4, lengthPrefix: .uint8)
        var generator = SeededGenerator(seed: 0xBAD1E)
        for index in 0..<200 {
            let payloads = (0..<Int.random(in: 0...6, using: &generator)).map { _ in generator.bytes(upTo: 4) }
            let badLength = UInt8.random(in: 5...UInt8.max, using: &generator)
            var stream = Data()
            for payload in payloads { stream += try format.encode(payload) }
            stream.append(badLength)
            let refusal = WireError.lengthExceedsMaximum(length: Int(badLength), maximum: 4)

            var decoder = FrameDecoder(format: format)
            var decoded: [Data] = []
            for chunk in generator.chunks(of: stream, maximumChunkLength: Int.random(in: 1...12, using: &generator)) {
                do {
                    decoded += try decoder.decode(chunk)
                } catch {
                    #expect(error == refusal, "case \(index)")
                }
            }
            #expect(decoded == payloads, "case \(index)")
            #expect(throws: refusal, "case \(index)") { try decoder.finish() }
        }
    }

    @Test func refusesANonCanonicalVarintLength() {
        var decoder = FrameDecoder(format: FrameFormat(maximumPayloadLength: 100, lengthPrefix: .leb128))
        #expect(throws: WireError.nonCanonical) { try decoder.decode(Data([0x81, 0x00, 0xAA])) }
    }

    @Test func refusesALengthBeyondInt() {
        var decoder = FrameDecoder(format: FrameFormat(maximumPayloadLength: 100, lengthPrefix: .uint64))
        #expect(throws: WireError.valueOutOfRange) { try decoder.decode(Data(repeating: 0xFF, count: 8)) }
        #expect(throws: WireError.valueOutOfRange) { try decoder.finish() }
    }

    @Test func refusesAVarintLengthThatNeverEnds() {
        var decoder = FrameDecoder(format: FrameFormat(maximumPayloadLength: 100, lengthPrefix: .leb128))
        #expect(throws: WireError.valueOutOfRange) { try decoder.decode(Data(repeating: 0x80, count: 10)) }
    }

    @Test func waitsForAVarintLengthSplitAcrossChunks() throws {
        var decoder = FrameDecoder(format: FrameFormat(maximumPayloadLength: 200, lengthPrefix: .leb128))
        #expect(try decoder.decode(Data([0x80])).isEmpty)
        #expect(try decoder.decode(Data([0x01])).isEmpty)
        #expect(try decoder.decode(Data(repeating: 9, count: 128)) == [Data(repeating: 9, count: 128)])
    }

    @Test func finishingInsideAFrameIsTruncation() throws {
        let format = FrameFormat(maximumPayloadLength: 100, lengthPrefix: .uint16)
        let stream = try format.encode(Data("hello".utf8))
        for cut in 1..<stream.count {
            var decoder = FrameDecoder(format: format)
            #expect(try decoder.decode(stream.prefix(cut)).isEmpty, "cut \(cut)")
            #expect(throws: WireError.truncated, "cut \(cut)") { try decoder.finish() }
        }
    }
}
