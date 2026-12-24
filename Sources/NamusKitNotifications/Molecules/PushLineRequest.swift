import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitWire

/// The fields of a request that sets an install's lines on a push relay, signed with its install key.
///
/// A line asks the relay to treat every pass made for one audience a certain way until a time, without the relay
/// learning whom the audience stands for: it's named by its entry key, the first 16 bytes of
/// SHA-256(install key | audience), the same for every pass made for that audience and nothing without one.
///
/// ```
/// fields     "install": the install key (32, unpadded base64url), "sig": the signature (64, the same),
///            "entries": [{"k": the entry key (16, the same), "deny", "quiet_until", "until"}]
/// signature  Ed25519 over: the label | request ID (16) | ts (8) | not before (8; 0 for none) |
///            the entry count (1) | each entry: k (16) | deny (1: 0 or 1) | quiet until (8) | until (8)
///            integers big-endian
/// ```
///
/// Each line here denies: the relay sends nothing for the audience's passes, and answers as if it had. Pure value code:
/// it doesn't log, and the pass book that uses it does.
struct PushLineRequest: Sendable {
    /// The size of an entry key.
    static let entryKeyByteCount = 16

    /// The label the signature begins with, as the relay checks it.
    let label: Data

    /// The entry key of `audience`'s line for the install whose key is `installKey`.
    static func entryKey(installKey: VerifyingKey, audience: PassAudience) -> Data {
        Data(SHA256.hash(data: installKey.rawRepresentation + audience.bytes).prefix(entryKeyByteCount))
    }

    /// The fields of the request with `requestID`, stamped `timestamp`, that deny every pass made for `audiences`
    /// until `lineLife` seconds after that time, signed with `installKey`.
    ///
    /// - Parameters:
    ///   - audiences: The audiences whose passes are denied, at most 255.
    ///   - lineLife: How long the relay keeps each line, in seconds.
    ///   - requestID: The request's 16-byte ID, which the signature covers.
    ///   - timestamp: The request's time, in whole seconds since 1970, which the signature covers.
    ///   - installKey: The install key whose public half is in every pass the install makes.
    /// - Throws: The signing key's error, which isn't expected.
    func fields(
        denying audiences: [PassAudience],
        for lineLife: Int64,
        requestID: Data,
        timestamp: Int64,
        signedWith installKey: SigningKey
    ) throws(IdentityError) -> [String: JSONValue] {
        precondition(audiences.count <= Int(UInt8.max), "A request carries at most 255 lines.")
        let install = installKey.verifyingKey
        let until = timestamp + lineLife
        var message = ByteWriter()
        message.write(label)
        message.write(requestID)
        message.write(UInt64(bitPattern: timestamp))
        message.write(UInt64(0))
        message.write(UInt8(audiences.count))
        var entries: [JSONValue] = []
        for audience in audiences {
            let key = Self.entryKey(installKey: install, audience: audience)
            message.write(key)
            message.write(UInt8(1))
            message.write(UInt64(0))
            message.write(UInt64(bitPattern: until))
            entries.append([
                "k": .string(Base64URL.encode(key)),
                "deny": true,
                "quiet_until": 0,
                "until": .number(Double(until))
            ])
        }
        let signature = try installKey.signature(for: message.data)
        return [
            "install": .string(install.base64URLEncodedString()),
            "sig": .string(signature.base64URLEncodedString()),
            "entries": .array(entries)
        ]
    }
}
