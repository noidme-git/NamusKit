import Foundation

/// Takes a byte stream in pieces of any size and returns the frames it completes.
///
/// A frame may arrive split anywhere, even inside its length, and one piece may carry many frames. However the
/// stream is cut, the same frames come out, in order. A frame longer than the format's maximum is refused from its
/// length, so what the decoder holds never grows past one allowed frame.
///
/// A length that can't be accepted means the stream's framing is lost. The frames completed before it are still
/// returned, then every later call throws the error, `finish()` included.
///
/// ```swift
/// var decoder = FrameDecoder(format: format)
/// for try await chunk in connection.chunks {
///     for frame in try decoder.decode(chunk) { handle(frame) }
/// }
/// try decoder.finish()
/// ```
public struct FrameDecoder: Sendable {
    /// The format the stream's frames are written in.
    public let format: FrameFormat
    private var buffer = Data()
    private var failure: WireError?

    /// Creates a decoder for a stream of frames written in `format`.
    public init(format: FrameFormat) {
        self.format = format
    }

    /// Bytes held for a frame that isn't complete yet.
    public var bufferedByteCount: Int { buffer.count }

    /// The payloads of the frames `chunk` completes, in order; empty while a frame is still arriving.
    ///
    /// - Throws: `WireError.lengthExceedsMaximum` when a frame announces a payload longer than the maximum, or the
    ///   error from a length prefix that can't be read: `nonCanonical`, or `valueOutOfRange` for one too large for
    ///   an `Int`. When `chunk` completes frames before the bad length, they're returned and the next call throws
    ///   instead.
    public mutating func decode(_ chunk: some Sequence<UInt8>) throws(WireError) -> [Data] {
        if let failure { throw failure }
        buffer.append(contentsOf: chunk)
        var frames: [Data] = []
        do {
            let consumed = try readFrames(into: &frames)
            if consumed > 0 {
                buffer = Data(buffer.dropFirst(consumed))
            }
        } catch {
            // Nothing after the bad length can be framed, but the frames before it are whole: deliver them now,
            // so what comes out doesn't depend on where the network cut the stream, and report the error next.
            failure = error
            buffer = Data()
            if frames.isEmpty { throw error }
        }
        return frames
    }

    /// Checks that the stream ended between frames.
    ///
    /// - Throws: `WireError.truncated` when part of a frame is still held, or the error that stopped the stream.
    public func finish() throws(WireError) {
        if let failure { throw failure }
        guard buffer.isEmpty else { throw .truncated }
    }

    /// Appends every whole frame in the buffer to `frames`, and returns how many bytes they took.
    private func readFrames(into frames: inout [Data]) throws(WireError) -> Int {
        var reader = ByteReader(buffer)
        while reader.isAtEnd == false {
            let frameStart = reader
            let length: Int
            do throws(WireError) {
                length = try reader.readLength(format.lengthPrefix)
            } catch .truncated {
                return frameStart.offset
            }
            guard length <= format.maximumPayloadLength else {
                throw .lengthExceedsMaximum(length: length, maximum: format.maximumPayloadLength)
            }
            guard reader.remainingByteCount >= length else { return frameStart.offset }
            frames.append(try reader.readBytes(count: length))
        }
        return reader.offset
    }
}
