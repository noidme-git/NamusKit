import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import NamusKitWire
import Testing

extension LogCoverageTests {
    // MARK: Logins with a proof of the install

    @Test func anAttestedLoginsKeyIDProofsChallengesAndLabelNeverReachTheLog() async throws {
        let attested = Data("alice's attestation".utf8)
        let asserted = Data("alice's assertion".utf8)
        let service = FakeAppAttest(keyIDs: ["alice-install-key"], attestations: [attested], assertions: [asserted])
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        let made = MadeProofs()
        let harness = RelayHarness(log: log)
        await harness.relay.setCredentials([
            .attested(
                signer: LocalSigner(alice),
                attestation: attestation,
                tagName: "alice-proof",
                label: "alice-v1",
                proofMade: made.keep
            )
        ])
        let socket = try await harness.open()

        // An assertion beside the attestation; once the relay knows the key, an assertion alone; then an assertion
        // the device fails to make.
        var logins = [try await acceptedLogin(answering: "alice-challenge-1", on: socket)]
        try await attestation.serverKnowsKey(try made.latestKeyID())
        logins.append(try await acceptedLogin(answering: "alice-challenge-2", on: socket))
        service.fail(.generateAssertion, with: .serverUnavailable)
        logins.append(try await acceptedLogin(answering: "alice-challenge-3", on: socket))
        #expect(await eventually { entries(saying: " accepted ").count == 3 })

        let proofs = logins.map { login in login.tags.filter { $0.name == "alice-proof" }.compactMap(\.values.first) }
        #expect(proofs == [["assertion", "attestation"], ["assertion"], []])
        let failure = "A credential's login tags for \(token(relayURL)) failed: AppAttestError.serverUnavailable"
        expectEntry(.warning, "nostr.relay", failure)
        // "alice" covers the key ID, the tag's name, the label and the challenges; the proofs go in base64url.
        expectNothingPersonal(revealing: logins)
        for entry in sink.entries {
            for proof in [attested, asserted] {
                for encoded in [proof.base64EncodedString(), Base64URL.encode(proof)] {
                    #expect(entry.message.contains(encoded) == false, "\(entry.message)")
                }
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
