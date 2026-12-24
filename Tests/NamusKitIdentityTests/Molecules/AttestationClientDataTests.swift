import Foundation
import NamusKitIdentity
import Testing

/// The client data a proof is over: each kind's lines, joined by a newline with none at the end, and its SHA-256.
///
/// The label is a neutral one, so the vectors hold no app's values. The digests were computed outside Swift, with
/// `printf '<the bytes>' | shasum -a 256`.
struct AttestationClientDataTests {
    static let label = "example-attest-v1"
    static let server = "wss://relay.example"
    static let challenge = "challenge-7f3a"
    static let loginKey = "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"
    static let keyID = "q2N8o+Z/0VbW1Tf3Lr4sH0z9Y6x0Pq7mJcWkVa1b2c4="

    @Test func anAssertionIsOverTheLabelItsKindTheServerTheChallengeAndTheLoginKey() {
        let clientData = AttestationClientData.assertion(
            label: Self.label,
            server: Self.server,
            challenge: Self.challenge,
            loginKey: Self.loginKey
        )

        let expected = """
            example-attest-v1
            assertion
            wss://relay.example
            challenge-7f3a
            79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798
            """
        #expect(clientData.bytes == Data(expected.utf8))
        #expect(clientData.hash.hex == "16f97750ab089799e694542270b252833f67055a82586841f557aea7ade996ed")
    }

    @Test func anAttestationIsOverTheLabelItsKindTheServerAndTheKeyID() {
        let clientData = AttestationClientData.attestation(label: Self.label, server: Self.server, keyID: Self.keyID)

        let expected = """
            example-attest-v1
            attestation
            wss://relay.example
            q2N8o+Z/0VbW1Tf3Lr4sH0z9Y6x0Pq7mJcWkVa1b2c4=
            """
        #expect(clientData.bytes == Data(expected.utf8))
        #expect(clientData.hash.hex == "7bdc019b8e9c54763814cbc6fff8c136de5d17b655bed70863603d8c8a1fea38")
    }

    @Test func clientDataOfAnotherFormIsHashedTheSameWay() {
        // FIPS 180-2's first SHA-256 example.
        let clientData = AttestationClientData(Data("abc".utf8))

        #expect(clientData.bytes == Data("abc".utf8))
        #expect(clientData.hash.hex == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func theLabelSeparatesOneAppsProofsFromAnothers() {
        let first = AttestationClientData.attestation(label: "first-v1", server: Self.server, keyID: Self.keyID)
        let second = AttestationClientData.attestation(label: "second-v1", server: Self.server, keyID: Self.keyID)

        #expect(first.bytes.starts(with: Data("first-v1\nattestation\n".utf8)))
        #expect(first != second)
        #expect(first.hash != second.hash)
    }
}

private extension Data {
    /// The bytes in lowercase hexadecimal.
    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
