/// What went wrong while reading or writing an encoded value.
///
/// The kit's decoders report bad input by throwing one of these, never by trapping, so bytes from the network can
/// be passed straight in. Decoding a ``JSONValue`` through a `Decoder` throws these for what only this kit checks,
/// such as how deeply the value nests, and the decoder's own errors for the rest.
public enum WireError: Error, Sendable, Hashable {
    /// The bytes ended before the value they started.
    case truncated
    /// Bytes were left over after the value ended.
    case trailingBytes(count: Int)
    /// A length is larger than the format allows.
    case lengthExceedsMaximum(length: Int, maximum: Int)
    /// A number doesn't fit the type it's read into or the field it's written to.
    case valueOutOfRange
    /// The value is spelled in a form its encoder never writes, so one value would have two encodings: a LEB128
    /// varint with redundant bytes, or base64url whose last character carries stray bits.
    case nonCanonical
    /// Text has a character its format doesn't allow there, at this offset in its UTF-8 bytes: a digit outside the
    /// alphabet, JSON out of place, or a JSON escape that names half of a surrogate pair.
    case invalidCharacter(offset: Int)
    /// Text has a length its encoding never produces: an odd number of hex digits, or base64url one character past
    /// a whole group.
    case invalidLength
    /// A string's bytes aren't valid UTF-8.
    case invalidUTF8
    /// A number a double can't carry: NaN or an infinity, one too large or too close to zero for a double, or a
    /// 64-bit integer that a double would turn into a different number.
    case unrepresentableNumber
    /// A JSON object repeats a key, at this offset in its UTF-8 bytes. Keys compare as Swift strings do, so one key
    /// spelled in two Unicode normalization forms is repeated too.
    case duplicateKey(offset: Int)
    /// JSON nests arrays and objects more deeply than the maximum, which keeps hostile input from exhausting the
    /// stack.
    case depthExceedsMaximum(maximum: Int)
}
