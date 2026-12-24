import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

extension LogCoverageTests {
    // MARK: Logins with a proof of the install

    @Test func anAttestedLoginsKeyIDProofsChallengesAndLabelNeverReachTheLog() async throws {
        let attested = Data("alice's attestation".utf8)
        let asserted = Data("alice's assertion".utf8)
        let service = FakeAppAttest(keyIDs: ["alice-install-key"], attestations: [attested], assertions: [asserted])
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        let harness = RelayHarness(log: log)
        await harness.relay.setCredentials([
            .attested(signer: LocalSigner(alice), attestation: attestation, tagName: "alice-proof", label: "alice-v1")
        ])
        let socket = try await harness.open()

        // An attestation; once the relay knows the key, an assertion; then an assertion the device fails to make.
        var logins = [try await acceptedLogin(answering: "alice-challenge-1", on: socket)]
        try await attestation.serverKnowsKey("alice-install-key")
        logins.append(try await acceptedLogin(answering: "alice-challenge-2", on: socket))
        service.fail(.generateAssertion, with: .serverUnavailable)
        logins.append(try await acceptedLogin(answering: "alice-challenge-3", on: socket))
        await waitUntil { entries(saying: " accepted ").count == 3 }

        let proofs = logins.map { login in login.tags.first { $0.name == "alice-proof" }?.values.first }
        #expect(proofs == ["attestation", "assertion", nil])
        let failure = "A credential's login tags for \(token(relayURL)) failed: AppAttestError.serverUnavailable"
        expectEntry(.warning, "nostr.relay", failure)
        // "alice" covers the key ID, the tag's name, the label and the challenges; the proofs go in base64.
        expectNothingPersonal(revealing: logins)
        for entry in sink.entries {
            for proof in [attested, asserted] {
                #expect(entry.message.contains(proof.base64EncodedString()) == false, "\(entry.message)")
            }
        }
    }

    /// Challenges the relay on `socket` with `challenge`, and accepts the login that answers it.
    private func acceptedLogin(answering challenge: String, on socket: ScriptedSocket) async throws -> Event {
        socket.deliver(.challenge(challenge))
        guard case .challengeResponse(let login) = try await socket.nextClientMessage() else {
            Issue.record("Expected a login")
            throw CancellationError()
        }
        socket.acknowledge(login)
        return login
    }
}
