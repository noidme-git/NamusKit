import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import NamusKitWire
import Testing

/// The URL every test relay has, unless a test gives another.
let relayURL = URL(string: "wss://relay.example.com")!

/// A second relay's URL, for pools.
let otherRelayURL = URL(string: "wss://relay.example.org")!

/// The date tests sign events at: 14 November 2023, 22:13:20 UTC.
let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

/// Keys made once for the whole run.
let alice = PrivateKey()
let bob = PrivateKey()

/// An event signed by `key`.
func makeEvent(
    _ content: String = "hello",
    by key: PrivateKey = alice,
    kind: Event.Kind = .textNote,
    tags: [Event.Tag] = [],
    at date: Date = fixedNow
) throws -> Event {
    try UnsignedEvent(author: key.publicKey, kind: kind, tags: tags, content: content, createdAt: date)
        .signed(with: key)
}

/// Bytes from hex, in tests.
func bytes(_ hex: String) throws -> Data {
    try Hex.decode(hex)
}

extension Relay.Configuration {
    /// No pings, so the clock has no sleepers but the test's own; 10 seconds to answer a publish.
    static var testing: Self {
        Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil))
    }
}

/// A relay wired to a scripted server and a manual clock: the test plays the relay's server.
struct RelayHarness {
    let server = ScriptedServer()
    let clock = ManualClock()
    let relay: Relay

    init(
        url: URL = relayURL,
        credentials: [PrivateKey] = [],
        configuration: Relay.Configuration = .testing,
        networkMonitor: (any NetworkMonitor)? = nil,
        log: Log = .disabled
    ) {
        relay = Relay(
            url: url,
            connector: server,
            networkMonitor: networkMonitor,
            credentials: credentials,
            configuration: configuration,
            clock: clock,
            now: { fixedNow },
            log: log
        )
    }

    /// Starts the relay, accepts its first socket, and returns it once the relay is open. Without a challenge wait
    /// only, since the socket then needs no messages to open.
    func open() async throws -> ScriptedSocket {
        await relay.start()
        let socket = try await server.nextSocket()
        socket.accept()
        await relay.waitUntil { $0 == .open }
        return socket
    }

    /// Drops `socket` as a lost connection, and accepts the relay's next one once its retry wait passes.
    func reconnect(after socket: ScriptedSocket) async throws -> ScriptedSocket {
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        await relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }
        // The default retry policy waits at most a second the first time.
        await waitUntil { clock.pendingWaits.contains { $0 <= .seconds(1) } }
        clock.advance(by: .seconds(1))
        let next = try await server.nextSocket()
        next.accept()
        await relay.waitUntil { $0 == .open }
        return next
    }
}

extension Relay {
    /// Returns once the relay's connection state matches `predicate`; at once when it already does.
    nonisolated func waitUntil(_ predicate: (WebSocketConnection.State) -> Bool) async {
        for await state in stateUpdates() where predicate(state) {
            return
        }
    }
}

/// A test's expectation about what a client sent, unmet.
struct UnexpectedMessage: Error {
    let message: SocketMessage
}

extension ScriptedSocket {
    /// The next text the relay sends on this socket, as it went over the socket.
    func nextSentText() async throws -> String {
        let message = try await nextSentMessage()
        guard case .text(let text) = message else { throw UnexpectedMessage(message: message) }
        return text
    }

    /// The next message the relay sends on this socket, read as a client message.
    func nextClientMessage() async throws -> ClientMessage {
        try await ClientMessage(parsing: nextSentText())
    }

    /// Sends a message to the relay, as its server.
    func deliver(_ message: RelayMessage) {
        deliver(.text(message.encoded()))
    }

    /// Answers a published event with OK, as a relay that accepted it.
    func acknowledge(_ event: Event, message: String = "") {
        deliver(.eventResult(eventID: event.id, isAccepted: true, reason: RelayReason(message)))
    }
}

/// Returns once `condition` holds, letting other tasks run in between, or records an issue and returns when the test
/// is cancelled first, as at its time limit.
func waitUntil(_ condition: () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    while await condition() == false {
        if Task.isCancelled {
            Issue.record("Gave up waiting: the test was cancelled", sourceLocation: sourceLocation)
            return
        }
        await Task.yield()
    }
}
