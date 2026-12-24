import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitWire

/// The fields of a request that sets an install's lines on a push relay, signed with its install key.
///
/// A line asks the relay to treat every pass made for one audience a certain way until a time, without the relay
/// learning whom the audience stands for: it's named by its entry key, the first 16 bytes of
/// SHA-256(install key | audience), the same for every pass made for that audience and nothing without one. A request
/// may also say that no pass the install made before a time counts.
///
/// ```
/// fields     "install": the install key (32, unpadded base64url), "sig": the signature (64, the same),
///            "not_before": whole seconds since 1970 (left out for none),
///            "entries": [{"k": the entry key (16, the same), "deny", "quiet_until", "until"}]
/// signature  Ed25519 over: the label | request ID (16) | ts (8) | not before (8; 0 for none) |
///            the entry count (1) | each entry: k (16) | deny (1: 0 or 1) | quiet until (8) | until (8)
///            integers big-endian
/// ```
///
/// A line here either denies, so the relay sends nothing for the audience's passes and answers as if it had, until
/// the line's life after the request's time; or it takes the line away, as deny false, quiet until 0 and until 0. Pure
/// value code: it doesn't log, and the pass book that uses it does.
struct PushLineRequest: Sendable {
    /// One line of a request.
    struct Entry: Sendable, Equatable {
        /// The audience whose passes it's for.
        let audience: PassAudience
        /// Whether it denies them; false takes the line away.
        let denies: Bool
    }

    /// The size of an entry key.
    static let entryKeyByteCount = 16

    /// The label the signature begins with, as the relay checks it.
    let label: Data

    /// The entry key of `audience`'s line for the install whose key is `installKey`.
    static func entryKey(installKey: VerifyingKey, audience: PassAudience) -> Data {
        Data(SHA256.hash(data: installKey.rawRepresentation + audience.bytes).prefix(entryKeyByteCount))
    }

    /// The fields of the request with `requestID`, stamped `timestamp`, that sets `entries` and, when given,
    /// `notBefore`, signed with `installKey`.
    ///
    /// - Parameters:
    ///   - entries: The lines, at most 255.
    ///   - notBefore: The time, in whole seconds since 1970, before which no pass the install made counts; nil for
    ///     none.
    ///   - lineLife: How long the relay keeps each line that denies, in seconds after `timestamp`.
    ///   - requestID: The request's 16-byte ID, which the signature covers.
    ///   - timestamp: The request's time, in whole seconds since 1970, which the signature covers.
    ///   - installKey: The install key whose public half is in every pass the install makes.
    /// - Throws: The signing key's error, which isn't expected.
    func fields(
        _ entries: [Entry],
        notBefore: Int64? = nil,
        lineLife: Int64,
        requestID: Data,
        timestamp: Int64,
        signedWith installKey: SigningKey
    ) throws(IdentityError) -> [String: JSONValue] {
        let install = installKey.verifyingKey
        let lines = lines(entries, lineLife: lineLife, timestamp: timestamp, installKey: install)
        let signed = message(of: lines, notBefore: notBefore, requestID: requestID, timestamp: timestamp)
        let signature = try installKey.signature(for: signed)
        var fields: [String: JSONValue] = [
            "install": .string(install.base64URLEncodedString()),
            "sig": .string(signature.base64URLEncodedString()),
            "entries": .array(lines.map { line in
                [
                    "k": .string(Base64URL.encode(line.key)),
                    "deny": .bool(line.denies),
                    "quiet_until": 0,
                    "until": .number(Double(line.until))
                ]
            })
        ]
        if let notBefore {
            fields["not_before"] = .number(Double(notBefore))
        }
        return fields
    }

    /// What the signature of the request with `requestID`, stamped `timestamp`, that sets `entries` and, when given,
    /// `notBefore`, covers, for the install whose key is `installKey`.
    func message(
        _ entries: [Entry],
        notBefore: Int64? = nil,
        lineLife: Int64,
        requestID: Data,
        timestamp: Int64,
        installKey: VerifyingKey
    ) -> Data {
        let lines = lines(entries, lineLife: lineLife, timestamp: timestamp, installKey: installKey)
        return message(of: lines, notBefore: notBefore, requestID: requestID, timestamp: timestamp)
    }

    /// A line as the relay reads it.
    private struct Line {
        let key: Data
        let denies: Bool
        let until: Int64
    }

    private func lines(_ entries: [Entry], lineLife: Int64, timestamp: Int64, installKey: VerifyingKey) -> [Line] {
        precondition(entries.count <= Int(UInt8.max), "A request carries at most 255 lines.")
        return entries.map { entry in
            Line(
                key: Self.entryKey(installKey: installKey, audience: entry.audience),
                denies: entry.denies,
                until: entry.denies ? timestamp + lineLife : 0
            )
        }
    }

    private func message(of lines: [Line], notBefore: Int64?, requestID: Data, timestamp: Int64) -> Data {
        var message = ByteWriter()
        message.write(label)
        message.write(requestID)
        message.write(UInt64(bitPattern: timestamp))
        message.write(UInt64(bitPattern: notBefore ?? 0))
        message.write(UInt8(lines.count))
        for line in lines {
            message.write(line.key)
            message.write(UInt8(line.denies ? 1 : 0))
            message.write(UInt64(0))
            message.write(UInt64(bitPattern: line.until))
        }
        return message.data
    }
}
