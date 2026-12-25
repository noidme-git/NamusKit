import Foundation
import NamusKitIdentity
import Synchronization

/// An install key's ID as App Attest gives it: the standard base64 of the key's 32-byte hash, with `+`, `/` and its
/// `=` of padding, so a test shows how a login's tag spells it.
let installKeyID = "NeX6b2ZWlxww4l4Ex3P0oXEsup/UlbJDFaEr+vNKJ88="

/// ``installKeyID`` as an attested login's tags and its attestation's client data hold it: the same 32 bytes in
/// unpadded base64url, 43 characters, worked out by hand.
let installKeyIDInTags = "NeX6b2ZWlxww4l4Ex3P0oXEsup_UlbJDFaEr-vNKJ88"

/// The proofs an attested credential handed the app, in the order its logins made them: what an app keeps, to tell
/// the attestation which key the relay accepted.
final class MadeProofs: Sendable {
    private let proofs = Mutex<[InstallAttestation.Proof]>([])

    /// Keeps `proof`, as a credential's `proofMade` hands it over.
    func keep(_ proof: InstallAttestation.Proof) {
        proofs.withLock { $0.append(proof) }
    }

    /// Every proof handed over so far.
    var all: [InstallAttestation.Proof] {
        proofs.withLock { $0 }
    }

    /// The key ID of the latest proof, which the test passes to `serverKnowsKey(_:)` as an app would.
    func latestKeyID() throws -> String {
        guard let keyID = all.last?.keyID else { throw NoProofYet() }
        return keyID
    }

    /// No proof was handed over yet.
    struct NoProofYet: Error {}
}
