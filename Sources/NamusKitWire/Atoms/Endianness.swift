// The standard library declares its own `ByteOrder` from iOS 27 and macOS 27, so this type takes the name SwiftNIO
// and swift-binary-parsing use instead. Once the kits require 27, deprecate it in favour of `Swift.ByteOrder`.

/// The order of a multi-byte integer's bytes.
public enum Endianness: Sendable, Hashable {
    /// Most significant byte first: network byte order.
    case big
    /// Least significant byte first.
    case little
}
