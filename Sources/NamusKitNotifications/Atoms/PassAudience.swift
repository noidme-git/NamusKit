import Foundation
import NamusKitWire

/// Whom a push pass is made for: a random value an app keeps for each person it gives passes to, or ``everyone``.
///
/// Make one for each person with ``init()`` and keep it with them. Every pass made for them carries it, and a pass
/// book revokes them all by it, while nobody can tell from it who they are or link it to the passes given to anyone
/// else.
///
/// It travels and is kept, through `Codable`, as its eight bytes in unpadded base64url.
public struct PassAudience: Sendable, Hashable, Codable {
    /// The size of an audience on the wire.
    static let byteCount = 8

    /// Everyone: the audience of the public pass, the one pass a device may publish for people it doesn't know.
    ///
    /// Anyone who holds the public pass may wake the device with it, alert only, once they prove a write to the key the
    /// pass is bound to; none of them may ring it. A pass book keeps one public pass at most and gives it back under
    /// this audience whenever it makes it again. Revoking this audience revokes the public pass every holder has, and
    /// the next one is new. Blocks never name it: the relay can't tell its holders apart, so an app blocks them on the
    /// device.
    public static let everyone = PassAudience(validBytes: Data(count: byteCount))

    /// The eight bytes a pass carries: those of a person's audience, or the public pass's own, never ``everyone``'s.
    let bytes: Data

    /// Makes a new audience from the system's secure random numbers: never ``everyone``.
    public init() {
        var generator = SystemRandomNumberGenerator()
        var bytes: Data
        repeat {
            bytes = Data((0..<Self.byteCount).map { _ in UInt8.random(in: 0...255, using: &generator) })
        } while bytes == Self.everyone.bytes
        self.bytes = bytes
    }

    /// The audience `bytes` spell, or nil when they aren't eight bytes.
    init?(bytes: Data) {
        guard bytes.count == Self.byteCount else { return nil }
        self.init(validBytes: bytes)
    }

    /// The audience `bytes`, eight of them, spell.
    private init(validBytes bytes: Data) {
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
