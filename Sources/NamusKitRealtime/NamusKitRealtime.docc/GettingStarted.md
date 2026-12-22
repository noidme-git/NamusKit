# Getting started

Open a connection that stays up, follow its state, and send and receive messages.

## Open a connection

A connection talks to one server. Give it the request every socket opens with, and start it:

```swift
import NamusKitRealtime

let connection = WebSocketConnection(request: URLRequest(url: URL(string: "wss://live.example.com/socket")!))
await connection.start()
```

By default, sockets go on a direct route with ``URLSessionWebSocketConnector``, the connection watches the system's
network with ``SystemNetworkMonitor``, pings the server after 15 quiet seconds, and retries any failure that may pass
forever, waiting from about a second up to half a minute between attempts, or as long as the server asks, up to five
minutes.

## Follow its state

``WebSocketConnection/state`` is the state now; ``WebSocketConnection/stateUpdates()`` starts with it and gets each
change:

```swift
for await state in connection.stateUpdates() {
    switch state {
    case .open:
        status = "Connected"
    case .connecting:
        status = "Connecting…"
    case .waitingToRetry(let date, _):
        status = "Reconnecting \(date.formatted(.relative(presentation: .named)))"
    case .waitingForNetwork:
        status = "Waiting for network"
    case .closed(.stopped):
        status = "Off"
    case .closed:
        status = "Couldn't connect"
    }
}
```

A connection closes by itself only when trying again won't help: when the server refuses the handshake with a status
another attempt would meet again (any 4xx but 408 and 429, and 501 and 505), closes with one of the
``WebSocketConnection/Configuration/nonRetryableCloseCodes``, or rejects the authentication; when the URL is invalid;
or when its retry policy gives up. Call ``WebSocketConnection/start()`` to try again; while it waits to retry, the
same call tries at once, as for a "Retry now" button.

## Send and receive

Read ``WebSocketConnection/messages()`` from one task at a time. The connection keeps what it receives until a reader
takes it, so a reader that stops, such as a view's task when the view goes away, loses nothing: the next call to
``WebSocketConnection/messages()`` reads on from there.

```swift
Task {
    for await message in connection.messages() {
        switch message {
        case .text(let text): handle(text)
        case .binary(let data): handle(data)
        }
    }
}
```

``WebSocketConnection/send(_:)`` returns once the message is written to an open socket, which means the system has
it, not yet the server. Messages wait in a bounded queue and go out in order while a socket is open:

```swift
do throws(RealtimeError) {
    try await connection.send(.text(#"{"type":"subscribe","topic":"news"}"#))
} catch .queueFull {
    showTryAgainLater()
} catch {
    showFailure(error)
}
```

## Authenticate every socket

When the server wants each socket to authenticate with a message, give the connection a ``SocketAuthenticator``. It
runs on every new socket, before the socket counts as open, with a ``PendingSocket`` to talk to the server on. Encode
the message with `JSONEncoder` rather than by putting a token into a string:

```swift
struct TokenAuthenticator: SocketAuthenticator {
    struct Hello: Encodable { let type = "auth"; let token: String }
    struct Answer: Decodable { let ok: Bool }

    let tokens: TokenStore

    func authenticate(_ socket: PendingSocket) async throws {
        let hello = try JSONEncoder().encode(Hello(token: try await tokens.current()))
        try await socket.send(.text(String(decoding: hello, as: UTF8.self)))
        guard case .text(let text) = try await socket.receive(),
              try JSONDecoder().decode(Answer.self, from: Data(text.utf8)).ok else {
            throw RealtimeError.authenticationRejected
        }
    }
}

let connection = WebSocketConnection(request: request, authenticator: TokenAuthenticator(tokens: tokens))
```

Restore anything else the server keeps per socket, such as subscriptions, in the same place, so that a reconnect or
a handover picks up where the last socket left off.

When the server wants a token in the opening request instead, as an `Authorization` header, wrap the connector so
that every socket asks for a fresh token:

```swift
struct BearerConnector: WebSocketConnector {
    let base: URLSessionWebSocketConnector
    let tokens: TokenStore

    func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
        var request = request
        guard let token = try? await tokens.current() else {
            throw .authenticationFailed
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await base.connect(request)
    }

    func networkRouteChanges() -> AsyncStream<Void> {
        base.networkRouteChanges()
    }
}
```

A server that refuses an expired token with 401 closes the connection, as another attempt with the same token would
meet the same answer: refresh the token, then call ``WebSocketConnection/start()``.

## Choose the network route

A ``URLSessionWebSocketConnector`` takes the same ``NamusKitAPI/NetworkRoute`` as an `APIClient`, so sockets can go
through a private route while a setting says so:

```swift
let route = SwitchableRoute(direct: DirectRoute(), private: privateRoute) {
    await settings.hidesNetworkAddress
}
let connection = WebSocketConnection(request: request, connector: URLSessionWebSocketConnector(route: route))

// After the person changes the setting:
await route.apply()
```

A socket takes its route as it opens. When the setting changes, the route's `apply()` signals the change through the
connector's ``WebSocketConnector/networkRouteChanges()``, and the connection closes every socket on the old route at
once, before it opens one on the new route, so nothing more goes out the old way. Messages not yet written wait for
the new socket.

## Log what it does

Give the connection a NamusKitCore `Log`, and it logs its states, attempts, failures and handovers under "realtime",
each socket's opening under "realtime.opening", and its pings under "realtime.heartbeat", never a URL, a header or
what a message says. The connector and the network monitor it makes by default log nothing, so pass ones made with
the same log to have them log too, under "realtime.connector" and "realtime.network":

```swift
let log = Log(category: "app", sink: SystemLogSink(subsystem: "com.example.app"), redactor: redactor)
let connection = WebSocketConnection(
    request: request,
    connector: URLSessionWebSocketConnector(log: log),
    networkMonitor: SystemNetworkMonitor(log: log),
    log: log
)
```

## Test without a network

A ``ScriptedServer`` takes every socket the connection opens, and the test plays the server. A
``ScriptedNetworkMonitor`` reports the networks the test sets. Every wait goes through the connection's clock, so give
it a clock that moves only when the test moves it: any `Clock` whose `Duration` is `Swift.Duration`. This kit doesn't
ship one; write a small manual clock in your test support, or use a clock library's test clock. Here `ManualClock` is
such a clock, with an `advance(by:)` that wakes the waits it passes:

```swift
let clock = ManualClock()
let server = ScriptedServer()
let network = ScriptedNetworkMonitor(path: NetworkPath(interface: .wifi))
let connection = WebSocketConnection(
    request: URLRequest(url: URL(string: "wss://example.com")!),
    connector: server,
    networkMonitor: network,
    clock: clock
)
await connection.start()

let first = try await server.nextSocket()
first.accept()
first.deliver(.text("welcome"))

network.setPath(NetworkPath(interface: .cellular))
clock.advance(by: .seconds(1))
let second = try await server.nextSocket()
second.accept()
```

To test what happens while a write is in progress, have the socket hold its writes with
``ScriptedSocket/setHoldsSends(_:)``, then finish or fail each one with ``ScriptedSocket/completeHeldSend()`` and
``ScriptedSocket/failHeldSend(with:)``.
