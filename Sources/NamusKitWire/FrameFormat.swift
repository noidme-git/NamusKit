import Foundation

/// How a byte stream separates its messages: each frame is its payload's length, then the payload.
///
/// The maximum protects a reader from a peer that announces a huge frame: a ``FrameDecoder`` refuses it from the
/// length alone, before buffering any of it.
///
/// ```swift
/// let format = FrameFormat(lengthPrefix: .uint32, maximumPayloadLength: 1 << 20)
/// try connection.send(format.encode(message))
/// ```
public struct FrameFormat: Sendable, Hashable {
    /// How each frame's payload length is written.
    public var lengthPrefix: IntegerEncoding
    /// The largest payload a frame may carry, in bytes.
    public var maximumPayloadLength: Int

    /// Creates a format whose frames carry at most `maximumPayloadLength` bytes, each after a length laid out as
    /// `lengthPrefix`.
    public init(lengthPrefix: IntegerEncoding = .uint32, maximumPayloadLength: Int) {
        precondition(maximumPayloadLength >= 0, "A frame's maximum payload length can't be negative")
        self.lengthPrefix = lengthPrefix
        self.maximumPayloadLength = maximumPayloadLength
    }

    /// One frame carrying `payload`.
    ///
    /// - Throws: `WireError.lengthExceedsMaximum` when the payload is longer than the maximum or than the prefix
    ///   can say.
    public func encode(_ payload: some Collection<UInt8>) throws(WireError) -> Data {
        guard payload.count <= maximumPayloadLength else {
            throw .lengthExceedsMaximum(length: payload.count, maximum: maximumPayloadLength)
        }
        var writer = ByteWriter(capacity: payload.count + 10)
        try writer.write(payload, lengthPrefix: lengthPrefix)
        return writer.data
    }
}
