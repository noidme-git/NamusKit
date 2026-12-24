import Foundation
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct AuthenticationTests {
    @Test func aSocketCountsAsOpenOnlyOnceAuthenticated() async throws {
        let authenticator = ChallengeAuthenticator()
        let harness = Harness(authenticator: authenticator)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        let sending = Task { try await harness.connection.send(.text("app message")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })
        #expect(harness.connection.state == .connecting)

        socket.deliver(.text("nonce-1"))
        await harness.connection.waitUntil(.open)
        try await sending.value
        #expect(socket.sentMessages == [.text("response:nonce-1"), .text("app message")])
    }

    @Test func theAuthenticatorRunsOnEveryNewSocket() async throws {
        let authenticator = ChallengeAuthenticator()
        let harness = Harness(authenticator: authenticator)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        first.accept()
        first.deliver(.text("nonce-1"))
        await harness.connection.waitUntil(.open)

        await harness.fail(first)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        second.deliver(.text("nonce-2"))
        await harness.connection.waitUntil(.open)
        #expect(authenticator.runs.value == 2)
        #expect(second.sentMessages == [.text("response:nonce-2")])
    }

    @Test func theServersAnswersDuringAuthenticationDontReachTheApp() async throws {
        let harness = Harness(authenticator: ChallengeAuthenticator())
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        socket.deliver(.text("nonce-1"))
        await harness.connection.waitUntil(.open)
        socket.deliver(.text("for the app"))

        var messages = harness.connection.messages().makeAsyncIterator()
        #expect(await messages.next() == .text("for the app"))
    }

    @Test func forwardedMessagesReachTheAppFirstAndInOrder() async throws {
        let authenticator = ClosureAuthenticator { socket in
            socket.forward(try await socket.receive())
            socket.forward(try await socket.receive())
            _ = try await socket.receive()
        }
        let harness = Harness(authenticator: authenticator)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        socket.deliver(.text("notice 1"))
        socket.deliver(.text("notice 2"))
        socket.deliver(.text("challenge"))
        socket.deliver(.text("after"))

        var messages = harness.connection.messages().makeAsyncIterator()
        #expect(await messages.next() == .text("notice 1"))
        #expect(await messages.next() == .text("notice 2"))
        #expect(await messages.next() == .text("after"))
    }

    @Test func thePendingSocketCarriesTheRequest() async throws {
        let seen = SeenURL()
        let authenticator = ClosureAuthenticator { socket in
            seen.set(socket.request.url)
        }
        let harness = Harness(authenticator: authenticator)
        _ = try await harness.open()
        #expect(seen.value == socketRequest.url)
    }

    @Test func aPendingSocketKeptAfterAuthenticationCanNoLongerBeUsed() async throws {
        let kept = KeptSocket()
        let authenticator = ClosureAuthenticator { socket in
            kept.set(socket)
        }
        let harness = Harness(authenticator: authenticator)
        let socket = try await harness.open()
        let pending = try #require(kept.value)

        await #expect(throws: RealtimeError.cancelled) {
            try await pending.send(.text("sneaking in"))
        }
        await #expect(throws: RealtimeError.cancelled) {
            _ = try await pending.receive()
        }
        #expect(socket.sentMessages.isEmpty)
    }

    @Test func aRejectedAuthenticationClosesTheConnection() async throws {
        let authenticator = ClosureAuthenticator { _ in
            throw RealtimeError.authenticationRejected
        }
        let harness = Harness(authenticator: authenticator)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()

        await harness.connection.waitUntil(.closed(.authenticationRejected))
        #expect(socket.isClosed)
    }

    @Test func anAuthenticatorsOwnErrorIsRetried() async throws {
        let authenticator = ClosureAuthenticator { _ in
            throw TokenExpired()
        }
        let harness = Harness(authenticator: authenticator)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()

        await harness.connection.waitUntil { $0.retryReason == .authenticationFailed }
        #expect(socket.isClosed)
    }

    @Test func aSocketThatFailsDuringAuthenticationCountsAsThatFailure() async throws {
        let harness = Harness(authenticator: ChallengeAuthenticator())
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        socket.fail(with: .closedByServer(code: 1008, reason: "policy"))

        await harness.connection.waitUntil { $0.retryReason == .closedByServer(code: 1008, reason: "policy") }
    }

    @Test func anAuthenticationThatTakesTooLongTimesOut() async throws {
        let harness = Harness(authenticator: ChallengeAuthenticator())
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(10)] })

        harness.clock.advance(by: .seconds(10))
        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(socket.isClosed)
    }
}

/// Keeps the URL an authenticator saw.
private final class SeenURL: Sendable {
    private let url = Mutex<URL?>(nil)

    func set(_ value: URL?) {
        url.withLock { $0 = value }
    }

    var value: URL? {
        url.withLock { $0 }
    }
}

/// Keeps the pending socket an authenticator was given.
private final class KeptSocket: Sendable {
    private let socket = Mutex<PendingSocket?>(nil)

    func set(_ value: PendingSocket) {
        socket.withLock { $0 = value }
    }

    var value: PendingSocket? {
        socket.withLock { $0 }
    }

    @Test func anAuthenticatorThatIgnoresCancellationFailsTheAttemptAtTheTimeout() async throws {
        let gate = Gate()
        let harness = Harness(authenticator: ClosureAuthenticator { _ in await gate.wait() })
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        #expect(await eventually { gate.waiterCount == 1 })
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(10)] })

        harness.clock.advance(by: .seconds(10))
        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(socket.isClosed)
        gate.open()
    }
}
