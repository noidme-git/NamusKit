import CryptoKit
import Foundation
import NamusKitWire

/// A push relay's wire format: how a request is sealed to the relay's key, and how its answer is opened.
///
/// Every request is exactly ``requestByteCount`` bytes and every answer exactly ``answerByteCount``, whatever they
/// carry, so nothing on the way learns more than that a request went and an answer came:
///
/// ```
/// request  version (1) | key ID (1) | encapsulated key (32) | ciphertext and tag (6,110)   6,144 bytes
///          HPKE (RFC 9180) base mode: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, ChaCha20-Poly1305
///          info: the request label; associated data: the first two bytes
///          inside: the JSON's length (2, big-endian) | the JSON | zeros                     6,094 bytes
/// answer   nonce (12) | AES-256-GCM ciphertext and tag (244)                               256 bytes
///          key: the request's HPKE context's 32-byte export for the answer label
///          associated data: the request ID's 16 bytes
///          inside: the JSON's length (2, big-endian) | the JSON | zeros                     228 bytes
/// ```
///
/// Only the device that sealed a request can open its answer, and only as the answer to that request. The labels come
/// from the app's ``PushRelayConfiguration``, so the kit holds none of its own.
///
/// Pure value code: it doesn't log, and the client that uses it does.
struct PushEnvelope: Sendable {
    /// Why a request couldn't be sealed.
    enum SealingError: Error, Equatable {
        /// The JSON is longer than ``maximumRequestJSONByteCount``.
        case tooLarge
        /// The request ID isn't ``requestIDByteCount`` bytes.
        case invalidRequestID
        /// CryptoKit couldn't seal it, which isn't expected.
        case sealingFailed
    }

    /// A request sealed and ready to post, with what opens its answer.
    struct SealedRequest: Sendable {
        /// The bytes to post: exactly ``PushEnvelope/requestByteCount``.
        let body: Data
        /// The request's ID, the answer's associated data.
        let requestID: Data
        /// The key the answer is sealed with, which the request's HPKE context exported.
        let answerKey: SymmetricKey

        /// The JSON of `answer` when it's this request's sealed answer, or nil for anything else: bytes of another
        /// size, sealed under another key or for another request, changed on the way, or padded with anything but
        /// zeros.
        func openAnswer(_ answer: Data) -> Data? {
            guard answer.count == PushEnvelope.answerByteCount,
                  let box = try? AES.GCM.SealedBox(combined: answer),
                  let plaintext = try? AES.GCM.open(box, using: answerKey, authenticating: requestID) else {
                return nil
            }
            return PushEnvelope.unpad(plaintext)
        }
    }

    /// The format's version, the first byte of every request.
    static let version: UInt8 = 1
    /// The size of every request.
    static let requestByteCount = 6_144
    /// The size of every answer.
    static let answerByteCount = 256
    /// The size of a request ID.
    static let requestIDByteCount = 16
    /// The version and the key ID: the request's associated data.
    static let headerByteCount = 2
    static let encapsulatedKeyByteCount = 32
    static let tagByteCount = 16
    static let nonceByteCount = 12
    static let answerKeyByteCount = 32
    /// The padded plaintext inside a request: 6,094 bytes.
    static let requestPlaintextByteCount = requestByteCount - headerByteCount - encapsulatedKeyByteCount - tagByteCount
    /// The most JSON a request carries: 6,092 bytes.
    static let maximumRequestJSONByteCount = requestPlaintextByteCount - 2
    static let ciphersuite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    /// The labels the relay's format is bound to.
    let labels: PushRelayConfiguration.Labels

    /// Seals a request's JSON to `serverKey`, with a fresh encapsulated key each time: a request sent again under the
    /// same ID gets a new seal.
    ///
    /// - Parameters:
    ///   - json: The request's JSON, at most ``maximumRequestJSONByteCount`` bytes.
    ///   - requestID: The request's ID, ``requestIDByteCount`` bytes, which its answer is bound to.
    ///   - serverKey: The relay's key to seal to; its ID goes in the second byte.
    /// - Throws: ``SealingError`` saying why it can't be sealed.
    func seal(_ json: Data, requestID: Data, to serverKey: PushServerKey) throws(SealingError) -> SealedRequest {
        let recipient: Curve25519.KeyAgreement.PublicKey
        do {
            recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverKey.key.rawRepresentation)
        } catch {
            throw .sealingFailed
        }
        return try seal(json, requestID: requestID, keyID: serverKey.id, to: recipient)
    }

    /// Seals a request's JSON to `recipient`, the relay's key named `keyID`, as CryptoKit takes it.
    ///
    /// CryptoKit makes the request's encapsulated key from the recipient key's type: X25519's own, which every request
    /// uses, makes a fresh one each time. The relay vectors pass a type that pins it, so their bytes are the same on
    /// every run; nothing else does.
    func seal<Recipient: HPKEDiffieHellmanPublicKey>(
        _ json: Data,
        requestID: Data,
        keyID: UInt8,
        to recipient: Recipient
    ) throws(SealingError) -> SealedRequest {
        guard requestID.count == Self.requestIDByteCount else { throw .invalidRequestID }
        guard let plaintext = Self.pad(json, to: Self.requestPlaintextByteCount) else { throw .tooLarge }
        let header = Data([Self.version, keyID])
        do {
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: Self.ciphersuite, info: labels.request)
            let ciphertext = try sender.seal(plaintext, authenticating: header)
            let answerKey = try sender.exportSecret(context: labels.answer, outputByteCount: Self.answerKeyByteCount)
            var body = header
            body.reserveCapacity(Self.requestByteCount)
            body.append(sender.encapsulatedKey)
            body.append(ciphertext)
            guard body.count == Self.requestByteCount else { throw SealingError.sealingFailed }
            return SealedRequest(body: body, requestID: requestID, answerKey: answerKey)
        } catch {
            throw .sealingFailed
        }
    }

    /// The JSON's length (two bytes, big-endian), the JSON, then zeros up to `byteCount`; nil when it doesn't fit.
    static func pad(_ json: Data, to byteCount: Int) -> Data? {
        guard json.count <= byteCount - 2 else { return nil }
        var writer = ByteWriter(capacity: byteCount)
        do {
            try writer.write(json, lengthPrefix: .uint16)
        } catch {
            return nil
        }
        writer.write(repeatElement(UInt8(0), count: byteCount - writer.data.count))
        return writer.data
    }

    /// The JSON in a padded plaintext, or nil when its length overruns it or anything but zeros follows it.
    static func unpad(_ plaintext: Data) -> Data? {
        var reader = ByteReader(plaintext)
        guard let json = try? reader.readBytes(lengthPrefix: .uint16),
              reader.readRemainingBytes().allSatisfy({ $0 == 0 }) else {
            return nil
        }
        return json
    }
}
