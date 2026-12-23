import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitNotifications

/// A push relay's side of the envelope, written from the format, not from the kit's code: it opens the requests the
/// kit seals, as a relay does.
///
///     request: version 1 | key ID | encapsulated key (32) | HPKE ciphertext and tag; 6,144 bytes; aad: bytes 0-1
///     inside:  length (2, big-endian) | JSON | zeros; 6,094 bytes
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
        do {
            var recipient = try HPKE.Recipient(
                privateKey: Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key.rawRepresentation),
                ciphersuite: .Curve25519_SHA256_ChachaPoly,
                info: labels.request,
                encapsulatedKey: Data(bytes[2..<34])
            )
            plaintext = try recipient.open(Data(bytes[34...]), authenticating: Data(bytes[0..<2]))
        } catch {
            throw .authentication
        }
        guard let json = Self.unpad(plaintext) else { throw .padding }
        return Opened(keyID: bytes[1], plaintext: plaintext, json: json)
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
        answer: Data("example-push/v1/resp".utf8)
    )
}
