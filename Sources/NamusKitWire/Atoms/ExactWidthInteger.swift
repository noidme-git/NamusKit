/// An integer type that's as wide on every platform, so its bytes mean the same to every reader: `Int8` through
/// `Int64`, `UInt8` through `UInt64`, `Int128` and `UInt128`.
///
/// ``ByteWriter`` and ``ByteReader`` write and read integers of these types only. `Int` and `UInt` don't conform:
/// they're as wide as the platform's word, and an integer literal is an `Int` unless it's given a type, so
/// `writer.write(1)` would write eight bytes where one was meant. It doesn't compile; write `UInt8(1)` instead, and
/// convert a count first, as in `UInt32(count)`.
///
/// A type of your own may conform when it's stored in exactly `bitWidth / 8` bytes, as the standard library's
/// integers are.
public protocol ExactWidthInteger: FixedWidthInteger {}

// The standard library's integers of one width.
extension Int8: ExactWidthInteger {}
extension Int16: ExactWidthInteger {}
extension Int32: ExactWidthInteger {}
extension Int64: ExactWidthInteger {}
extension Int128: ExactWidthInteger {}
extension UInt8: ExactWidthInteger {}
extension UInt16: ExactWidthInteger {}
extension UInt32: ExactWidthInteger {}
extension UInt64: ExactWidthInteger {}
extension UInt128: ExactWidthInteger {}
