import Foundation
import NamusKitWire

/// Whom a push pass is made for: a random value an app keeps for each person it gives passes to.
///
/// Make one for each person with ``init()`` and keep it with them. Every pass made for them carries it, and a pass
/// book revokes them all by it, while nobody can tell from it who they are or link it to the passes given to anyone
/// else.
///
/// It travels and is kept, through `Codable`, as its eight bytes in unpadded base64url.
public struct PassAudience: Sendable, Hashable, Codable {
    /// The size of an audience on the wire.
    static let byteCount = 8

    /// The eight bytes a pass carries.
    let bytes: Data

    /// Makes a new audience from the system's secure random numbers.
    public init() {
        var generator = SystemRandomNumberGenerator()
        bytes = Data((0..<Self.byteCount).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    /// The audience `bytes` spell, or nil when they aren't eight bytes.
    init?(bytes: Data) {
        guard bytes.count == Self.byteCount else { return nil }
        self.bytes = Data(bytes)
    }

    /// Decodes an audience from its eight bytes in unpadded base64url.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the text isn't eight bytes in that one spelling.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let bytes = try? Base64URL.decode(text), let audience = Self(bytes: bytes) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a pass audience.")
        }
        self = audience
    }

    /// Encodes the audience as its eight bytes in unpadded base64url.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Base64URL.encode(bytes))
    }
}
