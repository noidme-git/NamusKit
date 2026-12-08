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
network with ``SystemNetworkMonitor``, pings the server every 15 seconds, and retries forever, waiting from about a
second up to half a minute between attempts.

## Follow its state

``WebSocketConnection/state`` is the state now; ``WebSocketConnection/stateUpdates`` starts with it and gets each
change:

```swift
for await state in connection.stateUpdates {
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

A connection closes by itself only when trying again won't help, such as when the server refuses the handshake with
401 or 404, or when its retry policy gives up. Call ``WebSocketConnection/start()`` to try again; while it waits to
retry, the same call tries at once, as for a "Retry now" button.

## Send and receive

Read ``WebSocketConnection/messages`` from one task, for as long as the connection lives:

```swift
Task {
    for await message in connection.messages {
        switch message {
        case .text(let text): handle(text)
        case .binary(let data): handle(data)
        }
    }
}
```

``WebSocketConnection/send(_:)`` returns once the message is written to an open socket. While the connection isn't
open, messages wait in a bounded queue and go out in order once it is:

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

When the server wants each socket to authenticate, give the connection an ``Authenticator``. It runs on every new
socket, before the socket counts as open, with a ``PendingSocket`` to talk to the server on:

```swift
struct TokenAuthenticator: Authenticator {
    let tokens: TokenStore

    func authenticate(_ socket: PendingSocket) async throws {
        try await socket.send(.text(#"{"type":"auth","token":"\#(try await tokens.current())"}"#))
        guard case .text(let answer) = try await socket.receive(), answer.contains(#""ok":true"#) else {
            throw RealtimeError.authenticationRejected
        }
    }
}

let connection = WebSocketConnection(request: request, authenticator: TokenAuthenticator(tokens: tokens))
```

Restore anything else the server keeps per socket, such as subscriptions, in the same place, so that a reconnect or
a handover picks up where the last socket left off.

## Choose the network route

A ``URLSessionWebSocketConnector`` takes the same ``NamusKitAPI/NetworkRoute`` as an `APIClient`, so sockets can go
through a private route while a setting says so:

```swift
let route = SwitchableRoute(direct: DirectRoute(), private: privateRoute) {
    await settings.hidesNetworkAddress
}
let connection = WebSocketConnection(request: request, connector: URLSessionWebSocketConnector(route: route))
```

## Test without a network

A ``ScriptedServer`` takes every socket the connection opens, and the test plays the server. A
``ScriptedNetworkMonitor`` reports the networks the test sets, and a clock of the test's own makes every wait
instant:

```swift
let server = ScriptedServer()
let network = ScriptedNetworkMonitor(path: NetworkPath(interface: .wifi))
let connection = WebSocketConnection(
    request: URLRequest(url: URL(string: "wss://example.com")!),
    connector: server,
    networkMonitor: network,
    clock: testClock
)
await connection.start()

let first = try await server.nextSocket()
first.accept()
first.deliver(.text("welcome"))

network.setPath(NetworkPath(interface: .cellular))
testClock.advance(by: .seconds(1))
let second = try await server.nextSocket()
second.accept()
```
