import Foundation
import NamusKitCore
import NamusKitWire

/// Bech32 (BIP-173), the text form NIP-19 gives keys, IDs and links: a prefix, the separator `1`, then the data in a
/// 32-character alphabet with a six-character checksum.
///
/// NIP-19's links hold more than BIP-173's 90 characters allow, so the only bound is NIP-19's own: text over 5,000
/// characters is refused before it's read. A link's data is a run of records in ``tlv``'s layout.
enum Bech32 {
    private static let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)
    private static let generators: [UInt32] = [0x3b6a_57b2, 0x2650_8e6d, 0x1ea1_19fa, 0x3d42_33dd, 0x2a14_62b3]
    private static let checksumLength = 6

    /// The most characters text may have to be read: NIP-19's limit, so pasted text can't make a reader do more.
    static let maximumLength = 5_000

    /// The layout of a link's records (NIP-19): a one-byte type, a one-byte length, then the value, so a value holds
    /// at most 255 bytes.
    static let tlv = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)

    /// The most bytes of data whose text under `prefix` stays within ``maximumLength``.
    static func maximumDataCount(prefix: String) -> Int {
        (maximumLength - prefix.utf8.count - 1 - checksumLength) * 5 / 8
    }

    /// `data` under `prefix`, in lowercase.
    static func encode(_ data: some DataProtocol, prefix: String) -> String {
        let values = regroup(Array(data), fromBits: 8, toBits: 5, padding: true) ?? []
        let checksum = checksum(prefix: prefix, values: values)
        let characters = (values + checksum).map { Character(Unicode.Scalar(alphabet[Int($0)])) }
        return prefix + "1" + String(characters)
    }

    /// The data in `text`, which must carry `prefix`.
    ///
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32, and
    ///   ``NostrError/bech32PrefixMismatch(expected:found:)`` for valid text under another prefix.
    static func decode(_ text: String, prefix expectedPrefix: String) throws(NostrError) -> Data {
        let (prefix, data) = try decode(text)
        guard prefix == expectedPrefix else {
            throw .bech32PrefixMismatch(expected: expectedPrefix, found: prefix)
        }
        return data
    }

    /// The prefix and the data in `text`, the prefix in lowercase.
    ///
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32 or is longer than ``maximumLength``.
    static func decode(_ text: String) throws(NostrError) -> (prefix: String, data: Data) {
        guard text.utf8.count <= maximumLength else { throw .invalidBech32 }
        // Either case, but not both.
        guard text == text.lowercased() || text == text.uppercased() else { throw .invalidBech32 }
        let text = text.lowercased()
        guard let separator = text.lastIndex(of: "1"), text.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw .invalidBech32
        }
        let prefix = String(text[..<separator])
        let encoded = text[text.index(after: separator)...]
        guard !prefix.isEmpty, encoded.utf8.count >= checksumLength else { throw .invalidBech32 }
        var values: [UInt8] = []
        values.reserveCapacity(encoded.utf8.count)
        for character in encoded.utf8 {
            guard let value = alphabet.firstIndex(of: character) else { throw .invalidBech32 }
            values.append(UInt8(value))
        }
        guard polymod(expanded(prefix) + values) == 1,
              let bytes = regroup(Array(values.dropLast(checksumLength)), fromBits: 5, toBits: 8, padding: false) else {
            throw .invalidBech32
        }
        return (prefix, Data(bytes))
    }

    private static func checksum(prefix: String, values: [UInt8]) -> [UInt8] {
        let remainder = polymod(expanded(prefix) + values + [UInt8](repeating: 0, count: checksumLength)) ^ 1
        return (0..<checksumLength).map { UInt8((remainder >> (5 * (5 - UInt32($0)))) & 31) }
    }

    /// The prefix as the checksum reads it: each character's high bits, a zero, then each character's low bits.
    private static func expanded(_ prefix: String) -> [UInt8] {
        let bytes = Array(prefix.utf8)
        return bytes.map { $0 >> 5 } + [0] + bytes.map { $0 & 31 }
    }

    private static func polymod(_ values: [UInt8]) -> UInt32 {
        var checksum: UInt32 = 1
        for value in values {
            let top = checksum >> 25
            checksum = (checksum & 0x1ff_ffff) << 5 ^ UInt32(value)
            for (bit, generator) in generators.enumerated() where (top >> UInt32(bit)) & 1 == 1 {
                checksum ^= generator
            }
        }
        return checksum
    }

    /// `values` of `fromBits` bits each, regrouped into values of `toBits` bits. Without padding, leftover bits must
    /// be fewer than `fromBits` and all zero, as BIP-173 requires; otherwise it returns `nil`.
    private static func regroup(_ values: [UInt8], fromBits: Int, toBits: Int, padding: Bool) -> [UInt8]? {
        var accumulator = 0
        var bits = 0
        var result: [UInt8] = []
        let mask = (1 << toBits) - 1
        for value in values {
            accumulator = (accumulator << fromBits) | Int(value)
            bits += fromBits
            while bits >= toBits {
                bits -= toBits
                result.append(UInt8((accumulator >> bits) & mask))
            }
            accumulator &= (1 << bits) - 1
        }
        if padding {
            if bits > 0 {
                result.append(UInt8((accumulator << (toBits - bits)) & mask))
            }
        } else if bits >= fromBits || accumulator != 0 {
            return nil
        }
        return result
    }
}

extension PublicKey {
    /// Reads a public key from its `npub` form (NIP-19).
    ///
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32,
    ///   ``NostrError/bech32PrefixMismatch(expected:found:)`` for another kind of bech32 text, such as an `nsec`, and
    ///   ``NostrError/invalidKey`` when the data isn't a public key.
    public init(npub: String) throws(NostrError) {
        try self.init(rawRepresentation: Bech32.decode(npub, prefix: "npub"))
    }

    /// The key in its `npub` form (NIP-19), for people to read, copy and share.
    public var npub: String {
        Bech32.encode(rawRepresentation, prefix: "npub")
    }
}

extension PrivateKey {
    /// Reads a private key from its `nsec` form (NIP-19), as people back keys up.
    ///
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32,
    ///   ``NostrError/bech32PrefixMismatch(expected:found:)`` for another kind of bech32 text, such as an `npub`,
    ///   and ``NostrError/invalidKey`` when the data isn't a private key.
    public init(nsec: String) throws(NostrError) {
        try self.init(rawRepresentation: Bech32.decode(nsec, prefix: "nsec"))
    }

    /// The key in its `nsec` form (NIP-19). It's the secret itself: show it only when the person asks to back up
    /// their key, and never log it.
    public var nsec: String {
        Bech32.encode(rawRepresentation, prefix: "nsec")
    }
}

extension Event.ID {
    /// Reads an event ID from its `note` form (NIP-19).
    ///
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32,
    ///   ``NostrError/bech32PrefixMismatch(expected:found:)`` for another kind of bech32 text, and
    ///   ``NostrError/invalidEventID`` when the data isn't 32 bytes.
    public init(note: String) throws(NostrError) {
        try self.init(rawRepresentation: Bech32.decode(note, prefix: "note"))
    }

    /// The ID in its `note` form (NIP-19), for people to read, copy and share.
    public var note: String {
        Bech32.encode(rawRepresentation, prefix: "note")
    }
}

extension PersonKeys {
    /// The neutral mapping: a person's ID is their key's `npub` (NIP-19), which can't be mistaken for another scheme's
    /// identifier, such as a key's fingerprint in hex.
    ///
    /// Only an npub as its key writes it, in lowercase, maps to a key, so a person has one ID: any other ID, a
    /// private key's `nsec` included, has none.
    public static let npub = PersonKeys(
        key: { person in
            guard let key = try? PublicKey(npub: person.rawValue), key.npub == person.rawValue else { return nil }
            return key
        },
        person: { key in PersonID(rawValue: key.npub) }
    )
}
