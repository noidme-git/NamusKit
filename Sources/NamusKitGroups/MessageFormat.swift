import Foundation
import NamusKitIdentity
import NamusKitWire

/// The layout of a group message.
///
/// A header anyone can read says which key opens it: a format-version byte (1), the group's 32-byte identifier, the
/// epoch as eight big-endian bytes, then the 16-byte ``KeyID`` of the epoch's key, which tells apart two rotations
/// members made at once for one epoch. The rest is sealed with a key derived from the epoch's key
/// (HKDF-SHA256 with the info `group-message-key-v1`), by ``SecretKey/seal(_:authenticating:)`` with the header as
/// associated data, so a message can't be moved to another group, epoch or key. Sealed inside: the sender's 32-byte
/// fingerprint, their 64-byte Ed25519 signature, then the content. The signature covers the label
/// `group-message-v1`, the header and the content, so a member can't pass off their own message as another's.
enum MessageFormat {
    /// The format version this kit writes and reads.
    static let version: UInt8 = 1
    /// What the sender's signature covers first.
    static let signatureLabel = Data("group-message-v1".utf8)
    /// The HKDF info that derives the message key from an epoch's key.
    static let keyInfo = Data("group-message-key-v1".utf8)
    /// The length of the header.
    static let headerByteCount = 1 + GroupID.byteCount + 8 + KeyID.byteCount
    /// The length of the sender's fingerprint and signature at the start of the sealed part.
    static let senderByteCount = 32 + 64

    /// What a message's header says.
    struct Header {
        /// The group it was sent to.
        let groupID: GroupID
        /// The epoch whose key sealed it.
        let epoch: UInt64
        /// The identifier of the key that sealed it.
        let keyID: KeyID
        /// The header's bytes, the associated data of the seal.
        let bytes: Data
    }

    /// What a message holds, once opened and before its signature is checked.
    struct Opened {
        /// The fingerprint of the member who says they sent it.
        let sender: Fingerprint
        /// Their signature.
        let signature: Signature
        /// What was sent.
        let content: Data
        /// The bytes the signature covers.
        let signedBytes: Data
    }

    /// The header of a message.
    static func header(groupID: GroupID, epoch: UInt64, keyID: KeyID) -> Header {
        var writer = ByteWriter(capacity: headerByteCount)
        writer.write(version)
        writer.write(groupID.rawRepresentation)
        writer.write(epoch)
        writer.write(keyID.rawRepresentation)
        return Header(groupID: groupID, epoch: epoch, keyID: keyID, bytes: writer.data)
    }

    /// The header at the start of `message`.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` for another format version, and ``GroupsError/malformedData`` when
    ///   the message is too short to hold a header and a seal.
    static func header(of message: Data) throws(GroupsError) -> Header {
        guard let first = message.first else { throw .malformedData }
        guard first == version else { throw .unsupportedVersion }
        guard message.count >= headerByteCount + senderByteCount else { throw .malformedData }
        var reader = ByteReader(message.prefix(headerByteCount))
        do {
            _ = try reader.read(UInt8.self)
            let groupID = try GroupID(rawRepresentation: reader.readBytes(count: GroupID.byteCount))
            let epoch = try reader.read(UInt64.self)
            guard let keyID = KeyID(rawRepresentation: try reader.readBytes(count: KeyID.byteCount)) else {
                throw GroupsError.malformedData
            }
            return Header(groupID: groupID, epoch: epoch, keyID: keyID, bytes: Data(message.prefix(headerByteCount)))
        } catch {
            throw .malformedData
        }
    }

    /// `content` sent to `groupID` in `epoch`, signed by `sender` and sealed with the epoch's `key`.
    ///
    /// - Throws: The Identity kit's error if CryptoKit can't sign or seal, which isn't expected.
    static func seal(
        _ content: Data,
        groupID: GroupID,
        epoch: UInt64,
        key: SecretKey,
        signedBy sender: Identity
    ) throws -> Data {
        let header = header(groupID: groupID, epoch: epoch, keyID: KeyID(of: key))
        let signature = try sender.signingKey.signature(for: signedBytes(header: header.bytes, content: content))
        var inner = Data(capacity: senderByteCount + content.count)
        inner.append(sender.fingerprint.rawRepresentation)
        inner.append(signature.rawRepresentation)
        inner.append(content)
        let sealed = try messageKey(from: key).seal(inner, authenticating: header.bytes)
        return header.bytes + sealed
    }

    /// Opens `message`, whose header is `header`, with the epoch's `key`.
    ///
    /// - Throws: ``GroupsError/authenticationFailed`` if the key doesn't open it or it was changed, and
    ///   ``GroupsError/malformedData`` if what it holds is too short.
    static func open(_ message: Data, header: Header, key: SecretKey) throws(GroupsError) -> Opened {
        let inner: Data
        do {
            inner = try messageKey(from: key).open(message.dropFirst(headerByteCount), authenticating: header.bytes)
        } catch {
            throw .authenticationFailed
        }
        guard inner.count >= senderByteCount,
              let sender = try? Fingerprint(rawRepresentation: inner.prefix(32)),
              let signature = try? Signature(rawRepresentation: inner.dropFirst(32).prefix(64)) else {
            throw .malformedData
        }
        let content = Data(inner.dropFirst(senderByteCount))
        return Opened(
            sender: sender,
            signature: signature,
            content: content,
            signedBytes: signedBytes(header: header.bytes, content: content)
        )
    }

    /// The key that seals messages in an epoch, derived from the epoch's key.
    static func messageKey(from key: SecretKey) -> SecretKey {
        key.derivedKey(info: keyInfo)
    }

    /// What a sender's signature covers: the label, the header, then the content.
    private static func signedBytes(header: Data, content: Data) -> Data {
        var bytes = signatureLabel
        bytes.append(header)
        bytes.append(content)
        return bytes
    }
}
