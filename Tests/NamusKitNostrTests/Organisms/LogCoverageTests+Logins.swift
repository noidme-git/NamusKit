import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

extension LogCoverageTests {
    // MARK: Logins through signers

    @Test func aLoginWhoseTagsFailOrWhoseSignerRefusesIsLoggedByTheErrorsTypeAndCase() async throws {
        let harness = RelayHarness(log: log)
        let withoutProof = RelayCredential(signer: LocalSigner(alice)) { _ in throw ProofUnavailable() }
        let refusing = RelayCredential(signer: FakeSigner(bob, answers: [.refusal]))
        await harness.relay.setCredentials([withoutProof, refusing])
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice))
        await waitUntil { await harness.relay.acceptedKeys == [alice.publicKey] }
        await waitUntil { !entries(saying: "didn't sign a login").isEmpty }

        let relay = token(relayURL)
        expectEntry(.warning, "nostr.relay", "A credential's login tags for \(relay) failed: ProofUnavailable")
        expectEntry(.error, "nostr.relay", "A signer didn't sign a login to \(relay): SignerError.refused")
        expectNothingPersonal()
    }

    @Test func aLoginForAnOlderChallengeIsDroppedAndLogged() async throws {
        let harness = RelayHarness(log: log)
        let signer = FakeSigner(alice, delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let socket = try await harness.open()

        // A second challenge comes while the first's login is signed: the first ends, and only the second goes.
        socket.deliver(.challenge("alice-challenge"))
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3)) }
        socket.deliver(.challenge("alice-second-challenge"))
        await waitUntil { !entries(saying: "Dropped a login").isEmpty }
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3)) }
        harness.clock.advance(by: .seconds(3))
        _ = try await readChallengeResponse(on: socket, challenge: "alice-second-challenge", key: alice)

        let relay = token(relayURL)
        expectEntry(.debug, "nostr.relay", "Dropped a login to \(relay) that came after its socket's login ended")
        #expect(entries(saying: "didn't sign a login").isEmpty)
        expectNothingPersonal()
    }

    @Test func loginsNotSignedInTimeAreCountedOnEitherSocket() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect(seconds: 2), log: log)
        let signer = FakeSigner(alice, delay: .seconds(3_600), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("alice-challenge"))
        socket.accept()

        // At connect, the setup gives up on the login at the credential timeout; then the open socket does.
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3_600)) }
        harness.clock.advance(by: .seconds(10))
        await harness.relay.waitUntil { $0 == .open }
        socket.deliver(.challenge("alice-later-challenge"))
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3_600)) }
        harness.clock.advance(by: .seconds(10))
        await waitUntil { entries(saying: "weren't signed in time").count == 2 }

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(relay) on a new socket")
        expectEntry(.warning, "nostr.relay", "1 credentials' logins to \(relay) weren't signed in time")
        expectNothingPersonal()
    }

    @Test func keysLeftOutOfASocketAreCountedOnly() async throws {
        let harness = RelayHarness(configuration: Relay.Configuration(maxCredentialsPerSocket: 1), log: log)
        await harness.relay.setCredentials([alice, bob, alice].map { RelayCredential(signer: LocalSigner($0)) })

        expectEntry(
            .warning,
            "nostr.relay",
            "Left out 2 of 3 credentials for \(token(relayURL)): a socket presents at most 1 key(s), each once"
        )
        expectEntry(.notice, "nostr.relay", "Credentials for \(token(relayURL)) changed: 1 key(s)")
        expectNothingPersonal()
    }
}
