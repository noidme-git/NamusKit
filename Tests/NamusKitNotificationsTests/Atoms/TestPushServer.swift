import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitNotifications

/// A push relay's side of the envelope, written from the format, not from the kit's code: it opens the requests the
/// kit seals and seals answers back, as a relay does.
///
///     request: version 1 | key ID | encapsulated key (32) | HPKE ciphertext and tag; 6,144 bytes; aad: bytes 0-1
///     inside:  length (2, big-endian) | JSON | zeros; 6,094 bytes
///     answer:  nonce (12) | AES-256-GCM ciphertext and tag; 256 bytes; key: Export(answer label, 32); aad: request ID
///     inside:  length (2, big-endian) | JSON | zeros; 228 bytes
struct TestPushServer: Sendable {
    /// Why a body didn't open.
    enum Refusal: Error, Equatable {
        case size, version, unknownKey, authentication, padding
    }

    /// A request the server opened.
    struct Opened: Sendable {
        /// The ID of the key it was sealed to.
        let keyID: UInt8
        /// The whole plaintext: the length, the JSON and the zeros.
        let plaintext: Data
        /// The JSON inside.
        let json: Data
        /// The key its answer is sealed with.
        let answerKey: SymmetricKey
    }

    let keys: [UInt8: PrivateAgreementKey]
    let labels: PushRelayConfiguration.Labels

    /// A server holding a fresh key under each of `keyIDs`.
    init(keyIDs: [UInt8] = [1], labels: PushRelayConfiguration.Labels = .example) {
        keys = Dictionary(uniqueKeysWithValues: keyIDs.map { ($0, PrivateAgreementKey()) })
        self.labels = labels
    }

    /// The same keys, under other labels.
    init(keys: [UInt8: PrivateAgreementKey], labels: PushRelayConfiguration.Labels) {
        self.keys = keys
        self.labels = labels
    }

    /// The public half of the key named `id`, as an app pins it.
    func serverKey(_ id: UInt8 = 1) -> PushServerKey {
        PushServerKey(id: id, key: keys[id]!.publicKey)
    }

    /// The server's pinned keys, in the order of their IDs.
    var serverKeys: [PushServerKey] {
        keys.keys.sorted().map(serverKey)
    }

    /// Opens a request body as the relay does: its size and version first, then the key its ID names. A server
    /// `acceptingAnyVersion` skips the version check, to show the version byte is bound to the ciphertext.
    func open(_ body: Data, acceptingAnyVersion: Bool = false) throws(Refusal) -> Opened {
        let bytes = [UInt8](body)
        guard bytes.count == 6_144 else { throw .size }
        guard bytes[0] == 1 || acceptingAnyVersion else { throw .version }
        guard let key = keys[bytes[1]] else { throw .unknownKey }
        let plaintext: Data
        let answerKey: SymmetricKey
        do {
            var recipient = try HPKE.Recipient(
                privateKey: Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key.rawRepresentation),
                ciphersuite: .Curve25519_SHA256_ChachaPoly,
                info: labels.request,
                encapsulatedKey: Data(bytes[2..<34])
            )
            plaintext = try recipient.open(Data(bytes[34...]), authenticating: Data(bytes[0..<2]))
            answerKey = try recipient.exportSecret(context: labels.answer, outputByteCount: 32)
        } catch {
            throw .authentication
        }
        guard let json = Self.unpad(plaintext) else { throw .padding }
        return Opened(keyID: bytes[1], plaintext: plaintext, json: json, answerKey: answerKey)
    }

    /// Seals `json` as the answer to the request with `requestID`, under `nonce`: a fresh one, as a relay's, unless a
    /// test pins it.
    static func sealAnswer(
        _ json: Data,
        requestID: Data,
        answerKey: SymmetricKey,
        nonce: AES.GCM.Nonce = AES.GCM.Nonce()
    ) -> Data {
        let length = Data([UInt8(json.count >> 8), UInt8(json.count & 0xFF)])
        let plaintext = length + json + Data(count: 226 - json.count)
        return sealAnswer(plaintext: plaintext, requestID: requestID, answerKey: answerKey, nonce: nonce)
    }

    /// Seals `plaintext` as it is, padded or not, as the answer to the request with `requestID`, under `nonce`.
    static func sealAnswer(
        plaintext: Data,
        requestID: Data,
        answerKey: SymmetricKey,
        nonce: AES.GCM.Nonce = AES.GCM.Nonce()
    ) -> Data {
        // swiftlint:disable:next force_try
        try! AES.GCM.seal(plaintext, using: answerKey, nonce: nonce, authenticating: requestID).combined!
    }

    /// The JSON in a padded plaintext, or nil when its length overruns it or anything but zeros follows it.
    static func unpad(_ plaintext: Data) -> Data? {
        let bytes = [UInt8](plaintext)
        guard bytes.count >= 2 else { return nil }
        let length = Int(bytes[0]) << 8 | Int(bytes[1])
        guard length <= bytes.count - 2, bytes[(2 + length)...].allSatisfy({ $0 == 0 }) else { return nil }
        return Data(bytes[2..<(2 + length)])
    }
}

extension PushRelayConfiguration.Labels {
    /// Labels no relay uses: the tests' own.
    static let example = PushRelayConfiguration.Labels(
        request: Data("example-push/v1/req".utf8),
        answer: Data("example-push/v1/resp".utf8),
        pass: Data("example-push/v1/pass".utf8),
        lines: Data("example-push/v1/set".utf8)
    )
}
