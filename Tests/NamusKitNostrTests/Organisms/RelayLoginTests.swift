import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Synchronization
import Testing

/// Logins through a signer (NIP-42): each is signed asynchronously, as by a signer that asks a person, carries the
/// proof tags its credential makes, and is bounded, with the relay's verdict, by the credential timeout.
@Suite(.timeLimit(.minutes(1)))
struct RelayLoginTests {
    // MARK: Signing

    @Test func aLoginGoesOnceItsSignerSignsAndWhatWaitedForItGoesAgainAfterTheVerdict() async throws {
        let harness = RelayHarness()
        let signer = FakeSigner(alice, delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        let request = ClientMessage.request(subscriptionID: "inbox", filters: [Filter()])
        #expect(try await socket.nextClientMessage() == request)
        socket.deliver(.closed(subscriptionID: "inbox", reason: RelayReason("auth-required: log in")))
        socket.deliver(.challenge("challenge-1"))

        // The signer takes 3 seconds: nothing goes before it signs, then the login does.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3)) })
        #expect(try socket.sentClientMessages() == [request])
        harness.clock.advance(by: .seconds(3))
        let login = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        #expect(signer.requests == [.sign(login.unsignedEvent)])

        socket.acknowledge(login)
        #expect(try await socket.nextClientMessage() == request)
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
        withExtendedLifetime(subscription) {}
    }

    @Test func aLoginAtConnectWaitsForItsSignerBeforeTheSubscriptionsGoOut() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect)
        let signer = FakeSigner(alice, delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3)) })
        #expect(socket.sentMessages.isEmpty)
        harness.clock.advance(by: .seconds(3))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
        withExtendedLifetime(subscription) {}
    }

    // MARK: Proof tags

    @Test func aCredentialsProofTagsFollowTheRelayAndTheChallenge() async throws {
        let harness = RelayHarness()
        let credential = RelayCredential(signer: LocalSigner(alice)) { context in
            let proof = [context.relay.absoluteString, context.challenge, context.publicKey.hexEncodedString()]
            return [Event.Tag("proof", proof)]
        }
        await harness.relay.setCredentials([credential])
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))

        guard case .challengeResponse(let login) = try await socket.nextClientMessage() else {
            Issue.record("Expected a login")
            return
        }
        #expect(login.author == alice.publicKey)
        #expect(login.tags == [
            Event.Tag("relay", [relayURL.absoluteString]),
            Event.Tag("challenge", ["challenge-1"]),
            Event.Tag("proof", [relayURL.absoluteString, "challenge-1", alice.publicKey.hexEncodedString()])
        ])
    }

    @Test func aLoginWhoseProofTagsFailGoesWithoutThem() async throws {
        let harness = RelayHarness()
        let credential = RelayCredential(signer: LocalSigner(alice)) { _ in throw ProofUnavailable() }
        await harness.relay.setCredentials([credential])
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))

        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
    }

    // MARK: Failing and running out of time

    @Test func aSignerThatRefusesCountsAsRefusedAtOnce() async throws {
        let harness = RelayHarness()
        let signer = FakeSigner(alice, answers: [.refusal], delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        let request = ClientMessage.request(subscriptionID: "inbox", filters: [Filter()])
        #expect(try await socket.nextClientMessage() == request)
        let refusal = RelayReason("auth-required: log in")
        socket.deliver(.closed(subscriptionID: "inbox", reason: refusal))
        socket.deliver(.challenge("challenge-1"))

        // The signer says no after 3 seconds, well within the credential timeout: no login is to come, so the refusal
        // is final then.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3)) })
        harness.clock.advance(by: .seconds(3))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
        #expect(try socket.sentClientMessages() == [request])
        #expect(await harness.relay.acceptedKeys.isEmpty)
    }

    @Test func aSignerThatNeverAnswersCountsAsRefusedOnceTheCredentialTimeoutPasses() async throws {
        let harness = RelayHarness()
        let signer = FakeSigner(alice, delay: .seconds(3_600), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        let request = ClientMessage.request(subscriptionID: "inbox", filters: [Filter()])
        #expect(try await socket.nextClientMessage() == request)
        let refusal = RelayReason("auth-required: log in")
        socket.deliver(.closed(subscriptionID: "inbox", reason: refusal))
        socket.deliver(.challenge("challenge-1"))

        // The credential timeout bounds the whole answer, signing included: at 10 seconds the key counts as refused,
        // what waited for it is refused, and the signer is asked no longer.
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(10), .seconds(3_600)] })
        harness.clock.advance(by: .seconds(10))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
        #expect(harness.clock.pendingWaits.isEmpty)
        #expect(try socket.sentClientMessages() == [request])
        #expect(await harness.relay.acceptedKeys.isEmpty)
    }

    @Test func aLoginAtConnectWhoseSignerNeverAnswersEndsAtTheCredentialTimeout() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect)
        let signer = FakeSigner(alice, delay: .seconds(3_600), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        // The setup waits 10 seconds from the challenge in all, then restores the subscription with no key accepted.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(3_600)) })
        harness.clock.advance(by: .seconds(10))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys.isEmpty)
        #expect(!harness.clock.pendingWaits.contains { $0 > .seconds(3_000) })
        withExtendedLifetime(subscription) {}
    }

    @Test func aLoginAtConnectWhoseSignerIgnoresCancellationStillEndsAtTheCredentialTimeout() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect)
        let signer = SignerIgnoringCancellation(alice)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        // The signer waits for a person who never answers, and ignores the setup giving up on it: 10 seconds after the
        // challenge, the setup restores the subscription all the same, with no key accepted.
        #expect(await eventually { signer.requestCount == 1 })
        harness.clock.advance(by: .seconds(10))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys.isEmpty)

        // When the signer answers at last, its login is dropped: what the relay sends next is the app's own.
        signer.release()
        #expect(await eventually { signer.answerCount == 1 })
        let probeFilters = [Filter(kinds: [.reaction])]
        let probe = try await harness.relay.subscribe(to: probeFilters, id: "probe")
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "probe", filters: probeFilters))
        #expect(try socket.sentClientMessages().allSatisfy { !$0.isLogin })
        withExtendedLifetime((subscription, probe)) {}
    }

    // MARK: Each socket's logins

    @Test func aChallengeOnANewSocketEndsTheOldSocketsLoginWhoseAnswerIsNeverSent() async throws {
        let handover = HandoverHarness(credentials: [])
        let signer = FakeSigner(alice, delay: .seconds(3), clock: handover.clock)
        await handover.relay.setCredentials([RelayCredential(signer: signer)])
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The first socket's relay challenges; a second later, while that login is still signed, the second's does.
        first.deliver(.challenge("challenge-1"))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(3)) })
        handover.clock.advance(by: .seconds(1))
        second.deliver(.challenge("challenge-2"))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(3)) })

        // The first socket's login has ended: its signer is asked no longer, and only the second's login goes.
        #expect(!handover.clock.pendingWaits.contains(.seconds(2)))
        handover.clock.advance(by: .seconds(3))
        second.acknowledge(try await readChallengeResponse(on: second, challenge: "challenge-2", key: alice))
        await handover.waitForTakeOver()
        #expect(await handover.relay.acceptedKeys == [alice.publicKey])
        #expect(try first.sentClientMessages().allSatisfy { !$0.isLogin })
        #expect(signer.requests.count == 2)
    }

    @Test func aNewSocketTakingOverEndsTheOldSocketsLogin() async throws {
        let handover = HandoverHarness(credentials: [])
        let signer = FakeSigner(alice, delay: .seconds(30), clock: handover.clock)
        await handover.relay.setCredentials([RelayCredential(signer: signer)])
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The first socket's relay challenges; its login is still signed when the second socket takes over, with no
        // challenge of its own.
        first.deliver(.challenge("challenge-1"))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(30)) })
        handover.clock.advance(by: HandoverHarness.challengeWait)
        await handover.waitForTakeOver()

        // That login has ended: its signer is asked no longer, and it never goes, on either socket.
        #expect(!handover.clock.pendingWaits.contains(.seconds(25)))
        handover.clock.advance(by: .seconds(30))
        #expect(try first.sentClientMessages().allSatisfy { !$0.isLogin })
        #expect(try second.sentClientMessages().allSatisfy { !$0.isLogin })
        #expect(await handover.relay.acceptedKeys.isEmpty)
    }

    // MARK: How many keys

    @Test func atMostSixteenKeysGoOnOneSocket() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect)
        let keys = (1...17).map { PrivateKey(testSeed: "key \($0)") }
        await harness.relay.setCredentials(keys.map { RelayCredential(signer: LocalSigner($0)) })
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        // The first 16 keys log in; once the relay accepts them, no verdict is left to wait for, and the subscription
        // goes out: the 17th key was left out.
        let presented = Array(keys.prefix(16))
        let logins = try await readChallengeResponses(on: socket, challenge: "challenge-1", keys: presented)
        for login in logins.values {
            socket.acknowledge(login)
        }
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [Filter()]))
        #expect(await harness.relay.acceptedKeys == Set(presented.map(\.publicKey)))
        #expect(try socket.sentClientMessages().filter(\.isLogin).count == 16)
        #expect(Relay.Configuration().maxCredentialsPerSocket == 16)
        withExtendedLifetime(subscription) {}
    }

    // MARK: Support

    /// A relay whose new sockets wait 2 seconds for a challenge, with no pings.
    static let challengedAtConnect = Relay.Configuration(
        connection: WebSocketConnection.Configuration(pingInterval: nil),
        challengeTimeout: .seconds(2)
    )
}

/// What a credential's proof tags throw when they can't make the proof.
struct ProofUnavailable: Error {}

/// A signer that ignores cancellation, as a bridge to a signer app or a remote signer that waits for a person: it signs
/// as its key does only once the test releases it, whether or not its request was cancelled meanwhile.
final class SignerIgnoringCancellation: NostrSigner, Sendable {
    private struct State {
        var requestCount = 0
        var answerCount = 0
        var isReleased = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    let publicKey: PublicKey
    private let key: LocalSigner
    private let state = Mutex(State())

    init(_ key: PrivateKey) {
        publicKey = key.publicKey
        self.key = LocalSigner(key)
    }

    /// How many requests to sign it has had.
    var requestCount: Int {
        state.withLock { $0.requestCount }
    }

    /// How many requests to sign it has answered.
    var answerCount: Int {
        state.withLock { $0.answerCount }
    }

    /// Answers the requests waiting, and every later one at once.
    func release() {
        let waiting = state.withLock { state in
            state.isReleased = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for request in waiting {
            request.resume()
        }
    }

    func sign(_ event: UnsignedEvent) async throws(SignerError) -> Event {
        await withCheckedContinuation { request in
            let isReleased = state.withLock { state in
                state.requestCount += 1
                if !state.isReleased {
                    state.waiting.append(request)
                }
                return state.isReleased
            }
            if isReleased {
                request.resume()
            }
        }
        defer { state.withLock { $0.answerCount += 1 } }
        return try await key.sign(event)
    }

    func seal(_ text: String, for publicKey: PublicKey) async throws(SignerError) -> String {
        try await key.seal(text, for: publicKey)
    }

    func open(_ payload: String, from publicKey: PublicKey) async throws(SignerError) -> String {
        try await key.open(payload, from: publicKey)
    }
}

extension ClientMessage {
    /// Whether the message is a login: a response to a relay's challenge.
    var isLogin: Bool {
        if case .challengeResponse = self { true } else { false }
    }
}
