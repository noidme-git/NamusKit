import CryptoKit
import Foundation

/// The client data an App Attest proof is over, and its SHA-256 ``hash``, which the device signs.
///
/// A server checks a proof by building the same bytes from what it knows, so the device never sends them. This type
/// builds them in one plain form, the fields joined by a newline, with none at the end:
///
/// - ``assertion(label:server:challenge:loginKey:)``: the label, `assertion`, the server, the challenge and the login
///   key;
/// - ``attestation(label:server:keyID:)``: the label, `attestation`, the server and the key ID.
///
/// The fields are joined as they're given. A server builds its own from values without a newline, such as its own
/// address and challenge, so a field that holds one gives client data no such server builds, never another server's.
/// A server that expects another form gets its bytes through ``init(_:)``.
///
/// ```swift
/// let assertion = AttestationClientData.assertion(
///     label: "example-attest-v1", server: "wss://relay.example", challenge: challenge, loginKey: publicKeyHex
/// )
/// ```
public struct AttestationClientData: Sendable, Equatable {
    /// The client data.
    public let bytes: Data

    /// Client data in a form of the server's own.
    ///
    /// - Parameter bytes: The client data, as the server builds it.
    public init(_ bytes: Data) {
        self.bytes = bytes
    }

    /// The SHA-256 of ``bytes``, 32 bytes: what App Attest signs over, as its client-data hash.
    public var hash: Data {
        Data(SHA256.hash(data: bytes))
    }

    /// The client data of an assertion: that this install, whose key the server knows, logs in with `loginKey` in
    /// answer to `challenge`.
    ///
    /// - Parameters:
    ///   - label: The name and version of the agreement between an app and its server, such as `example-attest-v1`,
    ///     which keeps one app's proofs from passing as another's.
    ///   - server: The server the proof is for, as the server names itself, such as a relay's URL.
    ///   - challenge: The challenge the server gave for this login.
    ///   - loginKey: The public key the login proves, in the form the server reads, such as hexadecimal.
    public static func assertion(label: String, server: String, challenge: String, loginKey: String) -> Self {
        lines(label, "assertion", server, challenge, loginKey)
    }

    /// The client data of an attestation: that the key named `keyID` belongs to this install, for `server`.
    ///
    /// - Parameters:
    ///   - label: The name and version of the agreement between an app and its server, such as `example-attest-v1`.
    ///   - server: The server the proof is for, as the server names itself, such as a relay's URL.
    ///   - keyID: The ID of the key being attested, spelled as the server reads it: as the device's App Attest service
    ///     gave it, or in another spelling of the same bytes that the app and its server agree on.
    public static func attestation(label: String, server: String, keyID: String) -> Self {
        lines(label, "attestation", server, keyID)
    }

    private static func lines(_ fields: String...) -> Self {
        Self(Data(fields.joined(separator: "\n").utf8))
    }
}
