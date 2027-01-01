import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

extension LogCoverageTests {
    // MARK: Logins through signers

    @Test func aLoginsChallengeKeyAndProofTagsNeverReachTheLog() async throws {
        // Each login's proof tags hold a secret and what it's bound to, as an attestation's do.
        let proof: LoginTags = { context in
            [Event.Tag("proof", ["alice-proof", context.challenge, context.publicKey.hexEncodedString()])]
        }
        let harness = RelayHarness(configuration: Self.challengedAtConnect(seconds: 2), log: log)
        let credentials = [alice, bob].map { RelayCredential(signer: LocalSigner($0), loginTags: proof) }
        await harness.relay.setCredentials(credentials)
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()

        // As the socket is set up, then once it's open: each time one key is accepted and the other refused.
        socket.deliver(.challenge("alice-challenge"))
        socket.accept()
        var logins = try await answerLogins(on: socket)
        await harness.relay.waitUntil { $0 == .open }
        socket.deliver(.challenge("alice-later-challenge"))
        logins += try await answerLogins(on: socket)
        #expect(await eventually {
            entries(saying: " accepted ").count == 2 && entries(saying: "refused a credential").count == 2
        })

        #expect(logins.allSatisfy { login in login.tags.contains { $0.name == "proof" } })
        expectNothingPersonal(revealing: logins)
    }

    @Test func aLoginWhoseTagsFailOrWhoseSignerRefusesIsLoggedByTheErrorsTypeAndCase() async throws {
        let harness = RelayHarness(log: log)
        let withoutProof = RelayCredential(signer: LocalSigner(alice)) { _ in throw ProofUnavailable() }
        let refusing = RelayCredential(signer: FakeSigner(bob, answers: [.refusal]))
        await harness.relay.setCredentials([withoutProof, refusing])
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice))
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
        #expect(await eventually { !entries(saying: "didn't sign a login").isEmpty })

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
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3)) })
        socket.deliver(.challenge("alice-second-challenge"))
        #expect(await eventually { !entries(saying: "Dropped a login").isEmpty })
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3)) })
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
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3_600)) })
        harness.clock.advance(by: .seconds(10))
        await harness.relay.waitUntil { $0 == .open }
        socket.deliver(.challenge("alice-later-challenge"))
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(10), .seconds(3_600)] })
        harness.clock.advance(by: .seconds(10))
        #expect(await eventually { entries(saying: "weren't signed in time").count == 2 })

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(relay) on a new socket")
        expectEntry(.warning, "nostr.relay", "1 credentials' logins to \(relay) weren't signed in time")
        expectNothingPersonal()
    }

    @Test func aSetupGivenUpOnDuringItsLoginLogsNoLoginAsFailedOrLate() async throws {
        let handover = HandoverHarness(credentials: [], log: log)
        let signer = FakeSigner(alice, delay: .seconds(30), clock: handover.clock)
        await handover.relay.setCredentials([RelayCredential(signer: signer)])
        _ = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The second socket's relay challenges; a second later, while its login is signed, the device moves again, so
        // the connection gives that setup up for a third socket, which takes the traffic over with no challenge.
        second.deliver(.challenge("alice-challenge"))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(30)) })
        handover.clock.advance(by: .seconds(1))
        handover.network.setPath(NetworkPath(interface: .wifi))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(1)) })
        handover.clock.advance(by: .seconds(1))
        let third = try await handover.harness.server.nextSocket()
        third.accept()
        #expect(await eventually { handover.clock.pendingWaits.contains(HandoverHarness.challengeWait) })
        handover.clock.advance(by: HandoverHarness.challengeWait)
        await handover.waitForTakeOver()

        // The second socket's login was ended with its setup: neither refused by its signer nor late.
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(token(relayURL)) on a new socket")
        #expect(entries(saying: "didn't sign a login").isEmpty)
        #expect(entries(saying: "weren't signed in time").isEmpty)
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

    /// Reads alice's and bob's logins, in the order their signers finished, and answers each as it comes: alice's
    /// accepted, and bob's refused with a reason that names alice. Returns them.
    private func answerLogins(on socket: ScriptedSocket) async throws -> [Event] {
        var logins: [Event] = []
        for _ in 0 ..< 2 {
            guard case .challengeResponse(let login) = try await socket.nextClientMessage() else {
                Issue.record("Expected a login")
                throw CancellationError()
            }
            if login.author == alice.publicKey {
                socket.acknowledge(login)
            } else {
                let refusal = RelayReason("restricted: alice")
                socket.deliver(.eventResult(eventID: login.id, isAccepted: false, reason: refusal))
            }
            logins.append(login)
        }
        return logins
    }
}
